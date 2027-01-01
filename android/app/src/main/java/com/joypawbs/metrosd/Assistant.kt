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
import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts

private val prompts = listOf(
    "Desde donde estoy, ¿cómo llego a la UASD?" to Icons.Rounded.NearMe,
    "¿Cómo voy de BlueMall a la Zona Colonial?" to Icons.Rounded.Train,
    "¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?" to Icons.Rounded.Route,
    "¿Cómo funciona la tarifa integrada de RD$35 en 90 minutos?" to Icons.Rounded.AttachMoney,
    "¿Cuáles son los horarios de Metro, SIT y OMSA?" to Icons.Rounded.Schedule
)

private fun Model.answer(text: String) {
    val key = text.key().trim('?', '¿', '.', ' ')
    fun respond(answer: String) { messages.add(text to answer) }
    fun planResponse(a: Stop?, b: Stop?) {
        if (a == null || b == null) { respond("No reconocí las estaciones. Prueba «De Mamá Tingó a Concepción Bona»."); return }
        val route = net.route(a,b,flags)
        if (route == null) { respond("No encontré una ruta con las opciones elegidas. Revisa las opciones en Ruta."); return }
        val transfers = route.stops.zipWithNext().filter { (x,y) -> x.line != y.line }.joinToString(" ") { (x,y) ->
            "En ${x.name} cambia a ${y.line.code} por ${y.name}."
        }
        respond("De ${a.name} a ${b.name} · ${route.cost} · ${route.minutes} min\n" +
            route.lines.joinToString(" → ") { it.code } + "\n" + transfers)
    }
    fun stop(name: String) = net.search(name.trim().removePrefix("la ")).firstOrNull()
    val pair = Regex("(?:desde|de) (.+?) (?:a|hasta) (.+)").find(key)
    when {
        "donde estoy" in key -> findLocation { planResponse(it,stop(key.substringAfterLast(" a "))) }
        "horario" in key || "cierra" in key -> respond(services.joinToString("\n") { it.line.code + " · " + it.opens + " – " + it.closes } + "\nHora de Santo Domingo.")
        "tarifa" in key || "90 min" in key || "pasaje" in key -> respond(net.fares.getString("noteEs"))
        pair != null -> planResponse(stop(pair.groupValues[1]),stop(pair.groupValues[2]))
        else -> {
            val s = stop(key)
            if (s == null) respond("Puedo consultar rutas, horarios y tarifas sin conexión. Prueba «De Los Alcarrizos a la UASD».")
            else respond(s.name + " · " + s.line.name + "\n" + s.sector)
        }
    }
}
@Composable fun Assistant(m: Model) {
    var draft by rememberSaveable { mutableStateOf("") }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        it.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.let { text -> draft = text }
    }
    val keyboard = LocalSoftwareKeyboardController.current
    fun send() {
        if (draft.isNotBlank()) { m.answer(draft.trim()); draft = ""; keyboard?.hide() }
    }
    val state = rememberLazyListState()
    LaunchedEffect(m.messages.size) {
        if (m.messages.isNotEmpty()) state.animateScrollToItem(m.messages.lastIndex)
    }
    Column(Modifier.fillMaxSize().padding(bottom = if (WindowInsets.isImeVisible) 10.dp else 91.dp)) {
        Top(m,"Asistente") {
            Row(Modifier.glass(backdrop = false).clickable {
                if (m.messages.isNotEmpty()) m.messages.clear() else m.toast("Consultas locales de rutas, tarifas y horarios")
            }.padding(horizontal = 14.dp,vertical = 10.dp),verticalAlignment = Alignment.CenterVertically) {
                Icon(if(m.messages.isEmpty()) Icons.Rounded.Bolt else Icons.Rounded.Add,null)
                Text(if (m.messages.isEmpty()) "Rápido" else "Nueva consulta",fontWeight = FontWeight.SemiBold)
            }
        }
        LazyColumn(Modifier.weight(1f).fillMaxWidth(),state = state,contentPadding = PaddingValues(20.dp,14.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp)) {
            if (m.messages.isEmpty()) {
                item {
                    Row(verticalAlignment = Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        Image(painterResource(R.drawable.app_logo),null,Modifier.size(56.dp).clip(RoundedCornerShape(14.dp)))
                        Column {
                            Heading("¿Adónde quieres ir?")
                            Hint("Rutas, tarifas y horarios, incluso sin conexión.")
                        }
                    }
                }
                item {
                    Panel(pad = 0,gap = 0) {
                        prompts.forEachIndexed { i, (q,icon) ->
                            Row(Modifier.fillMaxWidth().clickable { m.answer(q) }.padding(horizontal = 16.dp,vertical = 16.dp),
                                horizontalArrangement = Arrangement.spacedBy(14.dp),verticalAlignment = Alignment.CenterVertically) {
                                val tone = listOf(blue,Color(0xff008bcc),Color(0xff008e86),Color(0xff258b45),Color(0xff7161ed))[i]
                                Box(Modifier.size(37.dp).background(tone.copy(.13f),CircleShape),Alignment.Center) {
                                    Icon(icon,null,Modifier.size(20.dp),tone)
                                }
                                Text(q,Modifier.weight(1f),fontSize = 16.sp,lineHeight = 20.sp,fontWeight = FontWeight.Medium)
                                Icon(Icons.Rounded.NorthEast,null,Modifier.size(16.dp),muted)
                            }
                            if (i != prompts.lastIndex) Box(Modifier.padding(start = 68.dp)) { Separator() }
                        }
                    }
                }
                item {
                    Row(verticalAlignment = Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                        Icon(Icons.Rounded.Verified,null,Modifier.size(20.dp),Color(0xff23b954))
                        Hint("Datos verificados el " + m.net.verified)
                    }
                }
            } else items(m.messages) { (q,a) ->
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(q,Modifier.align(Alignment.End).background(blue.copy(.13f),RoundedCornerShape(20.dp)).padding(16.dp))
                    Panel { Text(a) }
                }
            }
        }
        Row(Modifier.padding(horizontal = 20.dp),verticalAlignment = Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            CircleAction(Icons.Rounded.Mic,"Dictar") {
                try {
                    launcher.launch(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-DO"))
                } catch (_: android.content.ActivityNotFoundException) { m.toast("Dictado no disponible en este dispositivo.") }
            }
            BasicTextField(draft,{draft = it.take(500)},Modifier.weight(1f).glass(backdrop = false).padding(horizontal = 16.dp,vertical = 14.dp),
                textStyle = TextStyle(color = ink,fontSize = 16.sp), maxLines = 3, cursorBrush = SolidColor(blue),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),keyboardActions = KeyboardActions(onSend = {send()}),
                decorationBox = { inner -> if (draft.isEmpty()) Text("Escribe tu pregunta", color = muted,fontSize = 15.sp,maxLines = 1); inner() })
            Box(Modifier.size(46.dp).clip(CircleShape).background(Color(0xff0864a8)).clickable(enabled = draft.isNotBlank()) {send()},Alignment.Center) {
                Icon(Icons.Rounded.ArrowUpward,"Enviar",tint = Color.White.copy(if (draft.isEmpty()) .6f else 1f))
            }
        }
    }
}
