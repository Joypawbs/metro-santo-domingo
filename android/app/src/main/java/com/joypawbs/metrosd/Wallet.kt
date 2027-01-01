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
import androidx.compose.ui.graphics.drawscope.Stroke
import java.math.BigDecimal
import java.time.LocalTime

fun money(cents: Long) = "RD$" + BigDecimal.valueOf(cents,2).stripTrailingZeros().toPlainString()
fun parseAmount(text: String): Long? {
    if (!Regex("[0-9]{1,6}([,.][0-9]{1,2})?").matches(text)) return null
    return text.replace(',', '.').toBigDecimal().movePointRight(2).longValueExact()
}

@Composable fun Wallet(m: Model) {
    var fares by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 105.dp)) {
        Top(m, "Billetera") {
            CircleAction(Icons.Rounded.Add,"Agregar tarjeta") { m.sheet = Sheet.NewCard }
        }
        Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(22.dp)) {
            Row(Modifier.fillMaxWidth().background(ink.copy(.06f),CircleShape).padding(3.dp)) {
                listOf("Mis tarjetas", "Tarifas y 90 min").forEachIndexed { index, text ->
                    val chosen = fares == (index == 1)
                    Box(Modifier.weight(1f).clip(CircleShape).background(if (chosen) paper else Color.Transparent)
                        .clickable { fares = index == 1 }.padding(vertical = 7.dp),Alignment.Center) {
                        Text(text,fontSize = 14.sp,fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Medium)
                    }
                }
            }
            if (fares) {
                FareList(m)
                Action("Ventana de 90 minutos",Icons.Rounded.Timer,Modifier.fillMaxWidth(),true) { m.sheet = Sheet.Timer }
            } else if (m.card.isBlank()) {
                Panel {
                    Icon(Icons.Rounded.AccountBalanceWallet,null,Modifier.size(36.dp),blue)
                    Heading("Agrega tu tarjeta")
                    Hint("Anota tu saldo y tus viajes en este teléfono. No necesitas compartir números de tarjeta.")
                    Action("Agregar tarjeta",Icons.Rounded.Add,Modifier.fillMaxWidth(),true) { m.sheet = Sheet.NewCard }
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (m.cards.size > 1) Row(Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        m.cards.forEachIndexed { i, c ->
                            Link(c.name, if (i == m.current) Icons.Rounded.CheckCircle else Icons.Rounded.CreditCard) { m.selectCard(i) }
                        }
                    }
                    Box(Modifier.fillMaxWidth().heightIn(min = 210.dp).clip(RoundedCornerShape(28.dp))
                        .background(Brush.linearGradient(listOf(Color(0xff005aa5),Color(0xff0b4381),Color(0xff0a2541))))) {
                        Canvas(Modifier.matchParentSize()) {
                            repeat(6) { i ->
                                val x = size.width * .49f + i * 12.dp.toPx()
                                val y = size.height * .44f - i * 8.dp.toPx()
                                val p = Path().apply {
                                    moveTo(x,0f)
                                    cubicTo(x, size.height * .32f, x, y * .61f, size.width, y + size.height * .20f)
                                }
                                drawPath(p,Color.White.copy(.15f),style = Stroke(1.5.dp.toPx()))
                            }
                        }
                        CompositionLocalProvider(LocalContentColor provides Color.White) {
                            Column(Modifier.padding(20.dp)) {
                                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Rounded.Train,null,Modifier.size(30.dp))
                                    Spacer(Modifier.weight(1f))
                                    Text("METRO",fontSize = 12.sp,letterSpacing = 2.sp,fontWeight = FontWeight.Bold)
                                    IconButton({m.sheet = Sheet.EditCard},Modifier.size(32.dp)) { Icon(Icons.Rounded.MoreHoriz,"Editar tarjeta") }
                                }
                                Spacer(Modifier.height(44.dp))
                                Text(m.card,fontWeight = FontWeight.SemiBold,fontSize = 18.sp,maxLines = 1,overflow = TextOverflow.Ellipsis)
                                Text("Metro y Teleférico",fontSize = 13.sp,lineHeight = 17.sp)
                                Row(Modifier.fillMaxWidth(),horizontalArrangement = Arrangement.SpaceBetween,verticalAlignment = Alignment.Bottom) {
                                    Column {
                                        Text("Saldo anotado", fontSize = 12.sp,lineHeight = 16.sp)
                                        Amount(money(m.cents))
                                    }
                                    Text("${m.cents / (m.net.fares.getLong("metroSingleDOP")*100)} viajes",fontSize = 13.sp)
                                }
                            }
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        Action("Pasaje",Icons.Rounded.ConfirmationNumber,Modifier.weight(1f), true) { m.sheet = Sheet.Ticket }
                        Action("Recarga",Icons.Rounded.CreditCard,Modifier.weight(1f)) { m.sheet = Sheet.TopUp }
                    }
                }
            }
            if (m.until > m.now.toInstant().toEpochMilli()) Link("Ventana SIT activa",Icons.Rounded.Timer) { m.sheet = Sheet.Timer }
            ServiceList(m)
        }
    }
}

@Composable fun ServiceList(m: Model) {
    Panel {
        Row(Modifier.fillMaxWidth(),horizontalArrangement = Arrangement.SpaceBetween) {
            Heading("Últimas salidas")
            Heading(m.now.format(clockFormat))
        }
        Hint("Hora de Santo Domingo · Horarios previstos")
        Separator()
        m.services.forEach { service ->
            Row(Modifier.fillMaxWidth(),verticalAlignment = Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.size(35.dp).background(service.line.color.copy(.14f), CircleShape),Alignment.Center) {
                    Icon(modeIcon(service.line.mode),null,Modifier.size(19.dp),service.line.color)
                }
                Column(Modifier.weight(1f)) {
                    Text(service.line.name.substringBefore(" ("),fontWeight = FontWeight.SemiBold,fontSize = 15.sp,lineHeight = 19.sp)
                    Hint("Cierra " + LocalTime.parse(service.closes).format(clockFormat))
                }
                Text(if(service.open) "Abierto" else "Cerrado",
                    color = if (!service.open) muted else if (dim) Color(0xff52e483) else Color(0xff16743c),fontSize = 13.sp)
            }
        }
    }
}

@Composable fun FareList(m: Model) {
    val f = m.net.fares
    Panel {
        Heading("Tarifas")
        listOf("Metro o teleférico" to "metroSingleDOP", "Tarifa integrada" to "integratedCapDOP",
            "Tarjeta" to "cardDOP","10 viajes" to "multi10DOP","20 viajes" to "multi20DOP").forEach { (label,key) ->
            Row(Modifier.fillMaxWidth(),horizontalArrangement = Arrangement.SpaceBetween) {
                Text(label)
                Text("RD$" + f.getInt(key),fontWeight = FontWeight.SemiBold)
            }
        }
        Hint(f.getString("noteEs"))
    }
}

@Composable fun BalanceSheet(m: Model, type: Sheet) {
    val create = type == Sheet.NewCard || type == Sheet.EditCard
    val spend = type == Sheet.Ticket
    var name by rememberSaveable { mutableStateOf(if (type == Sheet.NewCard) "Mi tarjeta" else m.card) }
    var text by rememberSaveable { mutableStateOf(when {
        type == Sheet.NewCard -> ""
        create -> BigDecimal.valueOf(m.cents,2).stripTrailingZeros().toPlainString()
        spend -> (m.path?.fare?.takeIf { it > 0 } ?: 20).toString()
        else -> ""
    }) }
    val value = parseAmount(text)
    val valid = value != null && if (create) name.isNotBlank() else value > 0 && if (spend) value <= m.cents else m.cents + value <= 99999999
    if (create) OutlinedTextField(name,{name = it.take(35)},label = {Text("Nombre")},singleLine = true,modifier = Modifier.fillMaxWidth())
    Hint("Solo se guarda un registro local. No se realiza ningún pago ni recarga real.")
    if (spend && m.card.isBlank()) {
        Action("Agregar tarjeta",Icons.Rounded.Add,Modifier.fillMaxWidth(),true) { m.sheet = Sheet.NewCard }
        return
    }
    OutlinedTextField(text,{ text = it.take(10) },label = { Text(if (create) "Saldo en RD$" else "Importe en RD$") },
        singleLine = true,modifier = Modifier.fillMaxWidth(),keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
    if (spend && value != null && value > m.cents) Hint("Saldo anotado insuficiente.")
    Action(if (spend) "Anotar pasaje" else "Guardar",Icons.Rounded.Check,Modifier.fillMaxWidth(),true,valid) {
        if (value != null && valid) {
            m.updateBalance(if (create) value else if (spend) m.cents - value else m.cents + value, name.trim(), type == Sheet.NewCard)
            m.sheet = null
            m.toast("Saldo anotado · " + money(m.cents))
        }
    }
}
