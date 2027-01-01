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

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun Sheets(m: Model) {
    val page = m.sheet ?: return
    val title = when (page) {
        Sheet.Settings -> "Ajustes"
        Sheet.Origin -> "Origen"
        Sheet.Destination -> "Destino"
        Sheet.StopInfo -> m.chosen.name
        Sheet.Ticket -> "Registrar pasaje"
        Sheet.TopUp -> "Anotar recarga"
        Sheet.NewCard -> "Agregar tarjeta"
        Sheet.EditCard -> "Editar tarjeta"
        Sheet.Options -> "Opciones de ruta"
        Sheet.Details -> "Tu recorrido"
        Sheet.Trip -> "Viaje en curso"
        Sheet.Timer -> "Ventana SIT"
        Sheet.Favorites -> "Mis rutas"
        Sheet.Fares -> "Tarifa y formas de pago"
    }
    ModalBottomSheet(onDismissRequest = {m.sheet = null}, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = MaterialTheme.colorScheme.background,contentColor = ink) {
        key(page) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).imePadding().navigationBarsPadding().padding(bottom = 18.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) { Heading(title) }
                    CircleAction(Icons.Rounded.Close,"Cerrar") { m.sheet = null }
                }
                if (page == Sheet.Origin || page == Sheet.Destination) {
                    var q by rememberSaveable { mutableStateOf("") }
                    SearchField(q) { q = it }
                    val matches = remember(q) { m.net.search(q) }
                    LazyColumn(Modifier.fillMaxHeight(.74f).clip(RoundedCornerShape(24.dp)).background(paper)) {
                        if (matches.isEmpty()) item { Text("Sin coincidencias",Modifier.padding(18.dp)) }
                        items(matches, key = { it.id }) { stop ->
                            StopRow(stop) { if (page == Sheet.Origin) m.plan(a = stop) else m.plan(b = stop) }
                            Separator()
                        }
                    }
                } else Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                    when (page) {
                        Sheet.Settings -> {
                            Panel {
                                Heading("Apariencia")
                                listOf("Sistema","Claro","Oscuro").forEachIndexed { i, label ->
                                    Row(Modifier.fillMaxWidth().clickable {
                                        m.theme = i
                                        m.prefs.edit().putInt("theme",i).apply()
                                    }, verticalAlignment = Alignment.CenterVertically) {
                                        RadioButton(m.theme == i, null)
                                        Text(label,Modifier.padding(13.dp))
                                    }
                                }
                            }
                            Panel {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text("Reducir transparencia", Modifier.weight(1f))
                                    Switch(m.solid, {
                                        m.solid = it
                                        m.prefs.edit().putBoolean("solid", it).apply()
                                    })
                                }
                            }
                            Hint("Movilízate RD · Vista previa para Android\nRed verificada el " + m.net.verified +
                                ". Datos y cálculos de ruta disponibles sin conexión. Las calles del mapa se descargan de OpenStreetMap.")
                            Hint("El saldo y los favoritos se guardan en el teléfono. La ubicación se solicita al pulsar el botón correspondiente.")
                        }
                        Sheet.StopInfo -> {
                            val s = m.chosen
                            Panel {
                                Badge(s.line)
                                Text(s.sector)
                                Hint(if (s.accessible) "Acceso sin escalones verificado" else "Accesibilidad sin confirmar")
                                if (s.bank) Hint("Acepta tarjeta bancaria sin contacto")
                                m.services.find { it.line == s.line }?.let { Hint("Horario de hoy · ${it.opens} – ${it.closes}") }
                            }
                            Action("Usar como origen",Icons.Rounded.MyLocation,Modifier.fillMaxWidth()) { m.plan(a = s) }
                            Action("Ir hasta aquí",Icons.Rounded.NearMe,Modifier.fillMaxWidth(),true) { m.plan(b = s) }
                            Link("Mostrar en el mapa",Icons.Rounded.Map) { m.focus = s; m.mapPath = null; m.tab = 0; m.sheet = null }
                        }
                        Sheet.Options -> {
                            var options by remember {mutableIntStateOf(m.flags)}
                            Panel {
                                listOf(2 to "Sin escalones",1 to "Incluir autobuses").forEach { (mask,label) ->
                                    Row(Modifier.fillMaxWidth(),verticalAlignment = Alignment.CenterVertically) {
                                        Text(label,Modifier.weight(1f))
                                        Switch((options and mask) != 0, { options = options xor mask })
                                    }
                                }
                            }
                            Action("Aplicar",Icons.Rounded.Check,Modifier.fillMaxWidth(),true) { m.plan(options = options) }
                        }
                        Sheet.Favorites -> Panel {
                            m.saved.forEach { entry ->
                                val fields = entry.split('|')
                                val a = m.net.byId[fields[0]]
                                val b = m.net.byId[fields[1]]
                                if (a != null && b != null) Link(a.name + " → " + b.name,Icons.Rounded.Route) {
                                    m.plan(a,b,fields[2].toInt())
                                }
                            }
                        }
                        Sheet.Details -> m.path?.let { route ->
                            Text("${route.cost} · ${route.minutes} min · ${route.stops.size} paradas")
                            if (route.entries > 3) Hint("El importe es parcial. Confirma el total al validar.")
                            Panel {
                                route.stops.forEach { s ->
                                    Row(verticalAlignment = Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        Badge(s.line)
                                        Text(s.name)
                                    }
                                }
                            }
                        }
                        Sheet.Trip -> m.trip?.let { route ->
                            Panel {
                                val current = route.stops[m.step]
                                Badge(current.line)
                                Heading(current.name)
                                LinearProgressIndicator(progress = { m.step.toFloat() / route.stops.lastIndex.coerceAtLeast(1) },
                                    modifier = Modifier.fillMaxWidth())
                                Hint(route.stops.getOrNull(m.step+1)?.let { "Siguiente · " + it.name } ?: "Llegaste a tu destino")
                                if (m.step < route.stops.lastIndex) Action("Avanzar parada",Icons.Rounded.SkipNext,Modifier.fillMaxWidth(),true) { m.step++ }
                            }
                            Link("Finalizar viaje",Icons.Rounded.StopCircle) { m.trip = null; m.sheet = null }
                        }
                        Sheet.Timer -> {
                            val remaining = m.until - m.now.toInstant().toEpochMilli()
                            Hint("Inicia el contador al validar la primera entrada. No sustituye el reloj del operador.")
                            if (remaining > 0) Amount("${(remaining+59999)/60000} min restantes")
                            Action(if (remaining > 0) "Finalizar" else "Iniciar 90 minutos", Icons.Rounded.Timer,Modifier.fillMaxWidth(),true) {
                                m.timer(remaining <= 0)
                            }
                        }
                        Sheet.Ticket, Sheet.TopUp, Sheet.NewCard, Sheet.EditCard -> BalanceSheet(m,page)
                        Sheet.Fares -> FareList(m)
                        else -> Unit
                    }
                }
            }
        }
    }
}
