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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import dev.chrisbanes.haze.*
import dev.chrisbanes.haze.blur.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.semantics.Role

val blue @Composable get() = MaterialTheme.colorScheme.primary
val ink @Composable get() = MaterialTheme.colorScheme.onSurface
val muted @Composable get() = MaterialTheme.colorScheme.onSurfaceVariant
val paper @Composable get() = MaterialTheme.colorScheme.surface
val dim @Composable get() = paper.luminance() < .3f
val LocalBlur = compositionLocalOf<HazeState?> { null }
val LocalMapGlass = compositionLocalOf<GraphicsLayer?> { null }

// Un único fondo para buscador, filtros, panel y pestañas. El mapa interactivo y
// los controles conservan su resolución. Solo se reduce la capa desenfocada.
private const val BLUR_SCALE = 12f

@Composable
fun Modifier.mapGlassSource(): Modifier {
    val blur = LocalMapGlass.current ?: return this
    val map = rememberGraphicsLayer()
    val radius = with(LocalDensity.current) { 22.dp.toPx() / BLUR_SCALE }
    val effect = remember(radius) { BlurEffect(radius, radius, TileMode.Clamp) }
    return graphicsLayer().drawWithContent {
        map.record { this@drawWithContent.drawContent() }
        drawLayer(map)
        val w = kotlin.math.ceil(size.width / BLUR_SCALE).toInt().coerceAtLeast(1)
        val h = kotlin.math.ceil(size.height / BLUR_SCALE).toInt().coerceAtLeast(1)
        blur.renderEffect = effect
        blur.record(size = IntSize(w, h)) {
            scale(1f / BLUR_SCALE, pivot = Offset.Zero) { drawLayer(map) }
        }
    }
}

@Composable private fun Modifier.sampleMap(layer: GraphicsLayer): Modifier {
    var origin by remember { mutableStateOf(Offset.Zero) }
    return onGloballyPositioned { origin = it.positionInRoot() }.drawBehind {
        translate(-origin.x, -origin.y) {
            scale(BLUR_SCALE, pivot = Offset.Zero) { drawLayer(layer) }
        }
    }
}

@Composable
fun Modifier.glass(radius: Int = 30, onMap: Boolean = false, backdrop: Boolean = true): Modifier {
    val shape = RoundedCornerShape(radius.dp)
    val state = if (backdrop) LocalBlur.current else null
    val map = if (backdrop && onMap) LocalMapGlass.current else null
    val frosted = (map != null || state != null) && android.os.Build.VERSION.SDK_INT >= 31
    val tint = if (onMap) (if (dim) Color(0xff1b363e) else Color(0xffecf9fb)) else paper
    val fill = tint.copy(alpha = if (frosted) .63f else .94f)
    val glint = Color.White.copy(alpha = if (dim) .28f else .92f)
    val style = remember { HazeBlurStyle { blurRadius(22.dp) } }
    return this.shadow(5.dp, shape, clip = false, ambientColor = Color(0x30002545), spotColor = Color(0x30002545))
        .clip(shape)
        .then(when {
            map != null -> Modifier.sampleMap(map)
            frosted && state != null -> Modifier.hazeBlur(
                input = HazeInput.Sources(state), style = style,
                performanceMode = HazePerformanceMode.Performance
            )
            else -> Modifier
        })
        // La superficie y su texto pueden reutilizarse mientras se mueve el fondo.
        .then(if (map != null) Modifier.graphicsLayer {
            compositingStrategy = CompositingStrategy.Offscreen
        } else Modifier)
        .background(Brush.verticalGradient(listOf(fill, tint.copy(alpha = fill.alpha * .90f), fill)))
        .border(1.dp, Brush.linearGradient(listOf(glint, Color.Gray.copy(.16f), glint.copy(alpha = .32f))), shape)
}

@Composable
fun CircleAction(icon: ImageVector, label: String, size: Int = 46, color: Color = ink,
                 map: Boolean = false, action: () -> Unit) {
    Box(Modifier.size(size.dp).glass(size, map, map).clickable(role = Role.Button, onClick = action), Alignment.Center) {
        Icon(icon, label, Modifier.size(23.dp), tint = color)
    }
}

@Composable
fun Action(text: String, icon: ImageVector, modifier: Modifier = Modifier, primary: Boolean = false,
           enabled: Boolean = true, onClick: () -> Unit) {
    val color = if (primary) Color.White else ink
    Row(modifier.defaultMinSize(minHeight = 50.dp).alpha(if (enabled) 1f else .55f)
        .then(if (primary) Modifier.clip(CircleShape).background(Color(0xff087eee)) else Modifier.glass(backdrop = false))
        .clickable(enabled = enabled, role = Role.Button, onClick = onClick).padding(horizontal = 9.dp, vertical = 9.dp),
        horizontalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(19.dp), tint = color)
        Text(text, color = color, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Panel(modifier: Modifier = Modifier, gap: Int = 14, pad: Int = 20, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().background(paper, RoundedCornerShape(24.dp)).padding(pad.dp),
        verticalArrangement = Arrangement.spacedBy(gap.dp), content = content)
}

@Composable fun Badge(line: Line) {
    val text = if (line.color.luminance() > .21f) Color.Black else Color.White
    Row(Modifier.background(line.color, CircleShape).padding(horizontal = 9.dp, vertical = 3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(modeIcon(line.mode), null, Modifier.size(12.dp), text)
        Text(line.code, fontSize = 12.sp, lineHeight = 14.sp, color = text, fontWeight = FontWeight.Bold)
    }
}
fun modeIcon(mode: String) = when (mode) {
    "Metro" -> Icons.Rounded.Train
    "Teleférico" -> Icons.Rounded.DirectionsTransit
    else -> Icons.Rounded.DirectionsBus
}

@Composable fun Filters(selected: String, map: Boolean = false, choose: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        for (mode in modes + if (map) listOf("Tarjeta bancaria") else emptyList()) {
            val active = selected == mode
            val fg = if (active) Color.White else ink
            Row(Modifier.heightIn(min = 44.dp)
                .then(if (active) Modifier.clip(CircleShape).background(Color(0xff087eee)) else Modifier.glass(30, map, map))
                .clickable { choose(mode) }.padding(horizontal = 15.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                if (mode != modes.first()) Icon(if (mode == "Tarjeta bancaria") Icons.Rounded.CreditCard else modeIcon(mode), null, Modifier.size(16.dp), fg)
                Text(mode, fontSize = 14.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium, color = fg)
            }
        }
    }
}

@Composable fun Tabs(selected: Int, onSelect: (Int) -> Unit) {
    val tabs = listOf("Mapa" to Icons.Rounded.Map, "Ruta" to Icons.Rounded.Route,
        "Billetera" to Icons.Rounded.AccountBalanceWallet, "Estaciones" to Icons.Rounded.Train,
        "Asistente" to Icons.Rounded.AutoAwesome)
    val pos by animateFloatAsState(selected.toFloat(), spring(.78f, 460f), label = "Pestaña")
    BoxWithConstraints(Modifier.padding(horizontal = 17.dp, vertical = 10.dp).widthIn(max = 520.dp)
        .fillMaxWidth().glass(44, selected == 0).padding(5.dp)) {
        val width = maxWidth / tabs.size
        Box(Modifier.offset { IntOffset((width.toPx() * pos).toInt(), 0) }.width(width).height(54.dp)
            .background(ink.copy(alpha = .078f), CircleShape))
        Row(verticalAlignment = Alignment.CenterVertically) {
            tabs.forEachIndexed { i, (label, icon) ->
                val color by animateColorAsState(if (selected == i) blue else ink, label = "Icono")
                Column(Modifier.weight(1f).heightIn(min = 54.dp).clip(CircleShape).semantics { this.selected = i == selected }
                    .clickable(role = Role.Tab) { onSelect(i) }.padding(vertical = 5.dp),
                    verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(icon, null, Modifier.size(25.dp), color)
                    Text(label, color = color, fontSize = 10.sp, lineHeight = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                        overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable fun Separator() = HorizontalDivider(color = ink.copy(.10f))
@Composable fun Hint(text: String) = Text(text, color = muted, fontSize = 13.sp, lineHeight = 18.sp)
@Composable fun Heading(text: String) = Text(text, fontSize = 21.sp, lineHeight = 25.sp, fontWeight = FontWeight.Bold, letterSpacing = (-.55).sp)
@Composable fun Link(text: String, icon: ImageVector, onClick: () -> Unit) {
    Row(Modifier.heightIn(min = 44.dp).clickable(role = Role.Button, onClick = onClick), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(icon, null, Modifier.size(18.dp), tint = blue)
        Text(text, fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.Medium, color = blue)
    }
}
