package com.joypawbs.metrosd

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.activity.compose.BackHandler
import androidx.compose.ui.viewinterop.AndroidView
import org.osmdroid.config.Configuration
import org.osmdroid.util.GeoPoint
import org.osmdroid.views.MapView
import org.osmdroid.views.overlay.*
import org.osmdroid.tileprovider.tilesource.XYTileSource
import android.graphics.Bitmap
import android.graphics.Paint
import android.graphics.Canvas
import android.graphics.Point
import android.graphics.ColorMatrixColorFilter
import android.view.MotionEvent
import android.content.Intent
import android.net.Uri
import java.time.Duration

private fun Stop.point() = GeoPoint(lat,lon)
// Invertir la luminosidad conservando el tono de la costa y las zonas verdes.
private val nightTiles = ColorMatrixColorFilter(floatArrayOf(
     .28f, -.69f, -.59f, 0f, 254f,
    -.68f,  .32f, -.59f, 0f, 258f,
    -.68f, -.69f,  .42f, 0f, 263f,
       0f,    0f,    0f, 1f,   0f
))
private class Track(val points: List<GeoPoint>, val line: Polyline)

// En el mapa ampliado se conservan únicamente los fragmentos visibles de la
// red y los usados recientemente. Las zonas sin líneas ni paradas no se pintan.
private const val CELL = 384
private class Cell(val image: Bitmap?)

private class DetailGrid(
    private val tracks: List<Track>,
    private val lines: List<FloatArray>,
    private val stops: List<Stop>,
    private val centers: List<Point>,
    private val density: Float,
    private val radius: Float
) {
    private val cells = object : android.util.LruCache<Long, Cell>(20 * 1024) {
        override fun sizeOf(key: Long, value: Cell) = value.image?.let { it.byteCount / 1024 } ?: 16
    }
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    fun draw(canvas: Canvas, left: Int, top: Int, width: Int, height: Int) {
        for (row in Math.floorDiv(-top,CELL)..Math.floorDiv(height - top - 1,CELL)) {
            for (col in Math.floorDiv(-left,CELL)..Math.floorDiv(width - left - 1,CELL)) {
                val key = (row.toLong() shl 32) or (col.toLong() and 0xffffffffL)
                val x = col * CELL
                val y = row * CELL
                val cell = cells.get(key) ?: render(x,y).also { cells.put(key,it) }
                if (cell.image != null) canvas.drawBitmap(cell.image,(left+x).toFloat(),(top+y).toFloat(),null)
            }
        }
    }

    private fun render(x: Int, y: Int): Cell {
        var image: Bitmap? = null
        var buffer: Canvas? = null
        fun target(): Canvas = buffer ?: Bitmap.createBitmap(CELL,CELL,Bitmap.Config.ARGB_8888).let {
            image = it
            Canvas(it).apply { translate(-x.toFloat(),-y.toFloat()); buffer = this }
        }
        val pad = radius + 2
        val l = x - pad
        val t = y - pad
        val r = x + CELL + pad
        val b = y + CELL + pad
        lines.forEachIndexed { index, points ->
            for (i in points.indices step 4) {
                if ((points[i] < l && points[i+2] < l) || (points[i] > r && points[i+2] > r) ||
                    (points[i+1] < t && points[i+3] < t) || (points[i+1] > b && points[i+3] > b)) continue
                target().drawLines(points,i,4,tracks[index].line.outlinePaint)
            }
        }
        centers.forEachIndexed { index, center ->
            val cx = center.x.toFloat()
            val cy = center.y.toFloat()
            if (cx < l || cx > r || cy < t || cy > b) return@forEachIndexed
            paint.color = stops[index].line.color.toArgb()
            target().drawCircle(cx,cy,radius,paint)
            paint.color = android.graphics.Color.WHITE
            target().drawCircle(cx,cy,radius-2.2f*density,paint)
        }
        return Cell(image)
    }
}

private class NetworkOverlay(
    private val stops: List<Stop>,
    private val tracks: List<Track>,
    private val pick: (Stop) -> Unit
) : Overlay() {
    private val locations = stops.map { it.point() }
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val point = Point()
    private val bounds = (locations + tracks.flatMap { it.points }).takeIf { it.isNotEmpty() }?.let { points ->
        GeoPoint(points.maxOf { it.latitude }, points.minOf { it.longitude }) to
            GeoPoint(points.minOf { it.latitude }, points.maxOf { it.longitude })
    }
    private var cached: Bitmap? = null
    private var detail: DetailGrid? = null
    private var zoom = Double.NaN
    private var cacheAfter = 0L
    private var settle: Runnable? = null

    // En detalle, calcular las coordenadas una sola vez por nivel de zoom.
    // Un lote por línea evita un bitmap de toda la ciudad a escala de calle.
    private fun projectLines(map: MapView, left: Int, top: Int): List<FloatArray> {
        val projection = map.projection
        return tracks.map { track ->
            val segments = FloatArray((track.points.size - 1).coerceAtLeast(0) * 4)
            track.points.forEachIndexed { i, p ->
                projection.toPixels(p, point)
                val x = (point.x - left).toFloat()
                val y = (point.y - top).toFloat()
                if (i > 0) {
                    segments[i * 4 - 2] = x
                    segments[i * 4 - 1] = y
                }
                if (i < track.points.lastIndex) {
                    segments[i * 4] = x
                    segments[i * 4 + 1] = y
                }
            }
            segments
        }
    }

    // Mantener el recorte de osmdroid durante el gesto de zoom.
    override fun draw(canvas: Canvas, map: MapView, shadow: Boolean) {
        if (shadow) return
        val bounds = bounds ?: return
        val now = android.os.SystemClock.uptimeMillis()
        if (zoom != map.zoomLevelDouble) {
            if (!zoom.isNaN()) {
                cacheAfter = now + 180
                // Preparar el detalle al terminar el zoom, antes del siguiente arrastre.
                val redraw = settle ?: Runnable { map.invalidate() }.also { settle = it }
                map.removeCallbacks(redraw)
                map.postDelayed(redraw, 185)
            }
            zoom = map.zoomLevelDouble
            cached = null
            detail = null
        }
        val padding = (8 * map.resources.displayMetrics.density).toInt() + 2
        val projection = map.projection
        projection.toPixels(bounds.first, point)
        val left = point.x - padding
        val top = point.y - padding
        if (cached == null && detail == null && now >= cacheAfter) {
            projection.toPixels(bounds.second, point)
            val width = point.x - left + padding
            val height = point.y - top + padding
            if (width in 1..4096 && height in 1..4096 && width * height <= 4_000_000) {
                val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                val buffer = Canvas(image)
                buffer.translate(-left.toFloat(), -top.toFloat())
                val path = android.graphics.Path()
                for (track in tracks) {
                    path.rewind()
                    track.points.forEachIndexed { i, p ->
                        projection.toPixels(p, point)
                        if (i == 0) path.moveTo(point.x.toFloat(), point.y.toFloat())
                        else path.lineTo(point.x.toFloat(), point.y.toFloat())
                    }
                    buffer.drawPath(path, track.line.outlinePaint)
                }
                drawStops(buffer, map, wholeNetwork = true)
                cached = image
            } else {
                val density = map.resources.displayMetrics.density
                val centers = locations.map {
                    projection.toPixels(it,point)
                    Point(point.x - left,point.y - top)
                }
                detail = DetailGrid(tracks,projectLines(map,left,top),stops,centers,density,
                    density * if (zoom >= 13.5) 7f else 4.6f)
            }
        }
        val image = cached
        val grid = detail
        if (image != null) canvas.drawBitmap(image, left.toFloat(), top.toFloat(), null)
        else if (grid != null) grid.draw(canvas,left,top,map.width,map.height)
        else {
            tracks.forEach { it.line.draw(canvas, projection) }
            drawStops(canvas, map)
        }
    }

    override fun onDetach(map: MapView) {
        settle?.let { map.removeCallbacks(it) }
        settle = null
        cached = null
        detail = null
        tracks.forEach { it.line.onDetach(map) }
        super.onDetach(map)
    }

    private fun drawStops(canvas: Canvas, map: MapView, wholeNetwork: Boolean = false) {
        val factor = map.resources.displayMetrics.density
        val radius = if (map.zoomLevelDouble >= 13.5) 7f else 4.6f
        val projection = map.projection
        val extent = radius * factor
        stops.forEachIndexed { index, s ->
            projection.toPixels(locations[index], point)
            if (!wholeNetwork && (point.x < -extent || point.y < -extent ||
                point.x > map.width + extent || point.y > map.height + extent)) return@forEachIndexed
            paint.color = s.line.color.toArgb()
            canvas.drawCircle(point.x.toFloat(),point.y.toFloat(),radius*factor,paint)
            paint.color = android.graphics.Color.WHITE
            canvas.drawCircle(point.x.toFloat(),point.y.toFloat(),(radius-2.2f)*factor,paint)
        }
    }
    override fun onSingleTapConfirmed(e: MotionEvent, map: MapView): Boolean {
        var distance = 20f * map.resources.displayMetrics.density
        var best: Stop? = null
        val projection = map.projection
        for ((index,s) in stops.withIndex()) {
            projection.toPixels(locations[index],point)
            val d = kotlin.math.hypot(e.x - point.x, e.y - point.y)
            if (d < distance) { distance = d; best = s }
        }
        best?.let(pick)
        return best != null
    }
}

@Composable private fun Streets(m: Model, mode: String, modifier: Modifier) {
    val context = LocalContext.current
    val dark = dim
    val map = remember {
        Configuration.getInstance().apply {
            userAgentValue = "MovilizateRD/1.4 (+https://github.com/Joypawbs/metro-santo-domingo)"
            osmdroidBasePath = context.cacheDir.resolve("osm")
            osmdroidTileCache = osmdroidBasePath.resolve("tiles")
            expirationExtendedDuration = Duration.ofDays(7).toMillis()
        }
        MapView(context).apply {
            setTileSource(XYTileSource("OSM", 0, 19, 256, ".png",arrayOf("https://tile.openstreetmap.org/")))
            setMultiTouchControls(true)
            setTilesScaledToDpi(true)
            zoomController.setVisibility(org.osmdroid.views.CustomZoomButtonsController.Visibility.NEVER)
            controller.setZoom(11.4)
            controller.setCenter(GeoPoint(18.498,-69.92))
        }
    }
    DisposableEffect(map) {
        map.onResume()
        onDispose {
            map.onPause()
            map.onDetach()
        }
    }
    val route = m.mapPath
    val focus = m.focus
    LaunchedEffect(mode,route,focus,dark) {
        map.overlayManager.tilesOverlay.setColorFilter(if (dark) nightTiles else null)
        map.overlays.filterIsInstance<NetworkOverlay>().forEach { it.onDetach(map) }
        map.overlays.clear()
        val shown = route?.stops ?: m.net.stops.filter {
            mode == "Todas" || it.line.mode == mode || (mode == "Tarjeta bancaria" && it.bank)
        }
        val tracks = mutableListOf<Track>()
        fun drawLine(line: Line, points: List<GeoPoint>) {
            val path = Polyline(map)
            path.setPoints(points)
            path.outlinePaint.color = line.color.toArgb()
            path.outlinePaint.strokeWidth = context.resources.displayMetrics.density * (if (route == null) 3.3f else 5.5f)
            tracks.add(Track(points,path))
        }
        if (route == null) {
            shown.map { it.line }.distinct().forEach { line ->
                val track = m.net.tracks.optJSONObject(line.id)?.optJSONArray("puntos")
                if (track != null) drawLine(line,List(track.length()) {
                    val p = track.getJSONArray(it)
                    GeoPoint(p.getDouble(0),p.getDouble(1))
                })
            }
        } else route.stops.zipWithNext { a,b -> drawLine(a.line,listOf(a.point(),b.point())) }
        map.overlays.add(NetworkOverlay(shown,tracks,m::openStop))
        if (focus != null) {
            map.controller.setZoom(15.6)
            map.controller.animateTo(focus.point())
        } else if (route != null) {
            val bounds = org.osmdroid.util.BoundingBox.fromGeoPoints(shown.map { it.point() })
            map.post { if (map.width > 0) map.zoomToBoundingBox(bounds,false,map.width / 5,16.0,0L) }
        }
        map.invalidate()
    }
    AndroidView(factory = { map },modifier = modifier)
}

@Composable fun MapScreen(m: Model) {
    val time by remember(m) { derivedStateOf { m.now.format(clockFormat) } }
    var q by remember { mutableStateOf("") }
    var mode by remember { mutableStateOf("Todas") }
    var expanded by remember { mutableStateOf(false) }
    val r = m.mapPath
    val keyboard = LocalSoftwareKeyboardController.current
    val ctx = LocalContext.current
    val matches = remember(q) { m.net.search(q).take(6) }
    val services = m.services.filter { mode == "Todas" || mode == "Tarjeta bancaria" || it.line.mode == mode }
    BackHandler(q.isNotEmpty() || expanded) { q = ""; expanded = false; keyboard?.hide() }
    Box(Modifier.fillMaxSize()) {
        Streets(m, mode, Modifier.fillMaxSize().mapGlassSource())
        Column(Modifier.statusBarsPadding().padding(top = 12.dp)) {
            Row(Modifier.padding(horizontal = 20.dp),verticalAlignment = Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                SearchField(q,Modifier.weight(1f),true) { q = it }
                CircleAction(Icons.Rounded.Settings,"Ajustes",52,map = true) { m.sheet = Sheet.Settings }
            }
            Spacer(Modifier.height(9.dp))
            if (q.isNotBlank()) {
                LazyColumn(Modifier.padding(horizontal = 20.dp).heightIn(max = 300.dp).glass(24,true)) {
                    if (matches.isEmpty()) item { Text("Sin coincidencias", Modifier.padding(18.dp)) }
                    items(matches) { s -> StopRow(s) {
                        q = ""; keyboard?.hide(); mode = "Todas"; m.mapPath = null; m.focus = s; m.openStop(s)
                    } }
                }
            } else if (r == null) Filters(mode,true) { mode = it; m.focus = null }
        }
        val compact = LocalConfiguration.current.screenHeightDp < 550
        if (q.isEmpty() && !WindowInsets.isImeVisible) Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding()
            .widthIn(max = 640.dp).fillMaxWidth().padding(start = 20.dp,end = 20.dp,bottom = 96.dp),
            horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(),verticalAlignment = Alignment.Bottom,horizontalArrangement = Arrangement.SpaceBetween) {
                Text("© OpenStreetMap",color = ink,fontSize = 11.sp,modifier = Modifier.clip(CircleShape).background(paper.copy(.90f))
                    .clickable { ctx.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://www.openstreetmap.org/copyright"))) }
                    .padding(horizontal = 8.dp,vertical = 4.dp))
                if (!expanded && !compact) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CircleAction(Icons.Rounded.ConfirmationNumber,"Registrar pasaje",52,map = true) { m.sheet = Sheet.Ticket }
                    CircleAction(Icons.Rounded.NearMe,"Estación cercana",52,blue,true) {
                        m.findLocation { if (m.tab == 0) { m.focus = it; mode = "Todas"; m.mapPath = null; m.openStop(it) } }
                    }
                }
            }
            Column(Modifier.fillMaxWidth().glass(30,true).padding(19.dp),verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (r != null) {
                    Row(Modifier.fillMaxWidth(),verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Heading("${r.cost} · ${r.minutes} min")
                            Hint(r.stops.first().name + " → " + r.stops.last().name)
                            Hint("Recorrido esquemático")
                        }
                        IconButton({m.mapPath = null}) { Icon(Icons.Rounded.Close,"Cerrar ruta") }
                    }
                } else {
                    Row(Modifier.fillMaxWidth().clickable { expanded = !expanded },verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        val count = services.count { it.open }
                        Box(Modifier.size(9.dp).background(if (count > 0) Color(0xff24bd5a) else muted,CircleShape))
                        Column(Modifier.weight(1f)) {
                            Text("Servicio ahora",fontSize = 17.sp,fontWeight = FontWeight.SemiBold)
                            Hint(if (count == services.size) "Todas las líneas abiertas ($count)" else "$count de ${services.size} líneas abiertas")
                        }
                        Text(time,fontWeight = FontWeight.Bold,fontSize = 16.sp)
                        Icon(if (expanded) Icons.Rounded.ExpandMore else Icons.Rounded.ExpandLess,"Horarios")
                    }
                    if (expanded) {
                        LazyColumn(Modifier.heightIn(max = if (compact) 82.dp else 245.dp),verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            items(services) { s ->
                                Row(Modifier.fillMaxWidth(),horizontalArrangement = Arrangement.SpaceBetween) {
                                    Badge(s.line)
                                    Text(s.opens + " – " + s.closes)
                                }
                            }
                        }
                        Hint("Hora de Santo Domingo · Horarios previstos")
                    } else Row(Modifier.horizontalScroll(rememberScrollState()),verticalAlignment = Alignment.CenterVertically) {
                        services.forEach { s ->
                            Badge(s.line)
                            Text(" " + s.frequency,Modifier.padding(end = 14.dp),fontSize = 13.sp,fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
        }
    }
}
