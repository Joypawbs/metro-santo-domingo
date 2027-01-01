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

@Composable fun Planner(m: Model) {
    val r = m.path
    var expanded by rememberSaveable { mutableStateOf(false) }
    val notice = m.net.notice(m.now)
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 108.dp)) {
        Top(m, "Planificar ruta")
        Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
            if (m.trip != null) Action("Continuar viaje", Icons.Rounded.PlayArrow, Modifier.fillMaxWidth(), true) { m.sheet = Sheet.Trip }
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(paper.copy(.48f))
                .clickable { expanded = !expanded }.padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                Icon(Icons.Rounded.Thunderstorm, null, Modifier.size(18.dp), blue)
                Column(Modifier.weight(1f)) {
                    Text(notice?.optString("titleEs") ?: "Clima y teleférico", fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold)
                    AnimatedVisibility(expanded) {
                        Hint(notice?.optString("bodyEs") ?: "El teleférico puede suspenderse por tormentas eléctricas. Confirma el servicio antes de salir.")
                    }
                }
                Icon(if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, Modifier.size(19.dp), muted)
            }
            Panel(gap = 5, pad = 17) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Endpoint(m.from,"Origen",blue) { m.sheet = Sheet.Origin }
                        Box(Modifier.padding(start = 27.dp)) { Separator() }
                        Endpoint(m.to,"Destino",Color(0xffff3b30)) { m.sheet = Sheet.Destination }
                    }
                    Spacer(Modifier.width(9.dp))
                    CircleAction(Icons.Rounded.SwapVert,"Invertir viaje") { m.plan(m.to, m.from) }
                }
                Separator()
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Link("Desde aquí",Icons.Rounded.NearMe) {
                        m.findLocation { if (m.tab == 1) m.plan(a = it) }
                    }
                    Link(if (m.flags == 0) "Opciones" else "Opciones ✓", Icons.Rounded.Tune) { m.sheet = Sheet.Options }
                }
            }
            if (r == null || m.from == m.to) {
                Panel {
                    Heading(if (m.from == m.to) "Ya estás en tu destino" else "Sin ruta para estas opciones")
                    Hint(if (m.from == m.to) "No necesitas pagar pasaje." else "Revisa el acceso sin escalones o incluye autobuses.")
                }
            } else {
                Panel(gap = 19) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Column { Hint("Tarifa"); Amount(r.cost) }
                        Column(horizontalAlignment = Alignment.End) { Hint("Duración aprox."); Amount("${r.minutes} min") }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
                            r.lines.forEachIndexed { i, l ->
                                if (i > 0) Icon(Icons.Rounded.ChevronRight, null, Modifier.size(17.dp), muted)
                                Badge(l)
                            }
                        }
                        Hint("${r.stops.size} paradas")
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Action("Ver mapa", Icons.Rounded.Map, Modifier.weight(1f), true) {
                            m.mapPath = r
                            m.focus = null
                            m.tab = 0
                        }
                        Action(if (m.trip == null) "Iniciar" else "Viaje", Icons.Rounded.PlayArrow, Modifier.weight(1f)) {
                            if (m.trip == null) { m.trip = r; m.step = 0 }
                            m.sheet = Sheet.Trip
                        }
                    }
                    Separator()
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceAround) {
                        if (r.timer) Link(if (m.until > m.now.toInstant().toEpochMilli()) "Ventana SIT" else "Iniciar 90 min",Icons.Rounded.Timer) { m.sheet = Sheet.Timer }
                        Link("Explicar ruta",Icons.Rounded.AutoAwesome) { m.sheet = Sheet.Details }
                    }
                    Link("Tarifa y formas de pago",Icons.Rounded.CreditCard) { m.sheet = Sheet.Fares }
                    Link(if (m.favoriteKey() in m.saved) "Quitar de favoritos" else "Guardar favorito", Icons.Rounded.Star) { m.toggleFavorite() }
                }
            }
            if (m.saved.isNotEmpty()) Action("Mis rutas guardadas",Icons.Rounded.Bookmark,Modifier.fillMaxWidth()) { m.sheet = Sheet.Favorites }
        }
    }
}

@Composable fun Amount(text: String) = Text(text, fontSize = 28.sp, lineHeight = 34.sp, letterSpacing = (-.9).sp, fontWeight = FontWeight.Bold)
@Composable private fun Endpoint(s: Stop, label: String, dot: Color, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = action).padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.size(14.dp).background(dot.copy(.16f),CircleShape),Alignment.Center) {
            Box(Modifier.size(9.dp).background(dot,CircleShape))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Hint(label)
                Badge(s.line)
            }
            Text(s.name, fontSize = 17.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        Icon(Icons.Rounded.ChevronRight,null,Modifier.size(20.dp),muted)
    }
}

@Composable fun Directory(m: Model) {
    var filter by rememberSaveable { mutableStateOf("Todas") }
    var query by rememberSaveable { mutableStateOf("") }
    var search by rememberSaveable { mutableStateOf(false) }
    val list = remember(filter, query) { m.net.search(query).filter { filter == "Todas" || it.line.mode == filter }.groupBy { it.line } }
    Column(Modifier.fillMaxSize()) {
        Top(m,"Estaciones") {
            CircleAction(if (search) Icons.Rounded.Close else Icons.Rounded.Search, "Buscar estaciones") { search = !search; query = "" }
        }
        if (search) SearchField(query, Modifier.padding(horizontal = 20.dp)) { query = it }
        Filters(filter) { filter = it }
        key(filter, query) {
            LazyColumn(contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 102.dp)) {
                if (list.isEmpty()) item { Text("No se encontraron estaciones.", Modifier.padding(20.dp)) }
                list.forEach { (line,stops) ->
                    item {
                        Row(Modifier.padding(vertical = 14.dp, horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Badge(line)
                            Text(line.name, color = muted, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                        }
                    }
                    itemsIndexed(stops, key = { _,s -> s.id }) { i, s ->
                        val top = if (i == 0) 24.dp else 0.dp
                        val bottom = if (i == stops.lastIndex) 24.dp else 0.dp
                        Column(Modifier.clip(RoundedCornerShape(top,top,bottom,bottom)).background(paper)) {
                            StopRow(s) { m.openStop(s) }
                            if (i < stops.lastIndex) Box(Modifier.padding(start = 64.dp)) { Separator() }
                        }
                    }
                }
            }
        }
    }
}

@Composable fun StopRow(s: Stop, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = action).padding(horizontal = 15.dp, vertical = 17.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(39.dp).background(s.line.color,CircleShape), Alignment.Center) {
            Icon(modeIcon(s.line.mode), null, Modifier.size(21.dp), Color.White)
        }
        Column(Modifier.weight(1f)) {
            Text(s.name, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, lineHeight = 21.sp)
            Hint(s.line.code + " · " + s.sector)
        }
        if (s.bank) Icon(Icons.Rounded.CreditCard,"Acepta tarjeta bancaria",Modifier.size(17.dp),blue)
        if (s.accessible) Icon(Icons.Rounded.Accessible,"Sin escalones",Modifier.size(21.dp))
    }
}

@Composable fun SearchField(query: String, modifier: Modifier = Modifier, map: Boolean = false, set: (String) -> Unit) {
    Row(modifier.fillMaxWidth().glass(28,map,map).heightIn(min = 52.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Rounded.Search,null,Modifier.size(21.dp),muted)
        BasicTextField(query, set, Modifier.weight(1f), singleLine = true, textStyle = TextStyle(color = ink,fontSize = 16.sp),
            cursorBrush = SolidColor(blue), decorationBox = { inner ->
                if (query.isEmpty()) Text("Buscar estación o lugar",color = muted,fontSize = 16.sp, maxLines = 1,overflow = TextOverflow.Ellipsis)
                inner()
            })
        if (query.isNotEmpty()) IconButton({ set("") }, Modifier.size(32.dp)) { Icon(Icons.Rounded.Cancel,"Borrar") }
    }
}
