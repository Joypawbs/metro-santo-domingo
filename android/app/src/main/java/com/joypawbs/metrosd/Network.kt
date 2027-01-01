package com.joypawbs.metrosd

import android.content.Context
import androidx.compose.ui.graphics.Color
import java.text.Normalizer
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*

data class Line(val id: String, val code: String, val name: String, val mode: String, val color: Color)
data class Stop(val index: Int, val id: String, val name: String, val sector: String, val line: Line,
                val lat: Double, val lon: Double, val accessible: Boolean, val bank: Boolean)
data class Route(val fare: Int, val minutes: Int, val timer: Boolean, val stops: List<Stop>,
                 val lines: List<Line>, val entries: Int) {
    val cost get() = (if (entries > 3) "≥" else "") + "RD$" + fare
}
data class Service(val line: Line, val opens: String, val closes: String, val open: Boolean, val frequency: String)
val sdZone: ZoneId = ZoneId.of("America/Santo_Domingo")
val clockFormat: DateTimeFormatter = DateTimeFormatter.ofPattern("h:mm a", Locale.US)
val modes = listOf("Todas", "Metro", "Teleférico", "SIT", "OMSA")
private val accents = Regex("\\p{Mn}+")
private val spaces = Regex("\\s+")
fun String.key(): String = Normalizer.normalize(lowercase().trim(), Normalizer.Form.NFD)
    .replace(accents, "").replace(spaces, " ")
private fun JSONArray.rows() = List(length()) { getJSONObject(it) }
private fun JSONArray.strings() = List(length()) { getString(it) }

class Network(context: Context) {
    private val assets = context.assets
    private fun read(file: String) = assets.open(file).bufferedReader().use { it.readText() }
    private val red = JSONObject(read("red.json"))
    private val service = JSONObject(read("servicio.json"))
    val verified = red.getString("lastVerifiedDate")
    val fares = service.getJSONObject("fares")
    val tracks = JSONObject(read("trazados.json")).getJSONObject("lineas")
    private val contact = service.getJSONObject("contactless").getJSONArray("stationIds").strings().toSet()
    private val holidays = service.getJSONArray("holidays").strings().toSet()
    val lines = red.getJSONArray("lines").rows().associate { line ->
        val id = line.getString("id")
        val mode = when (line.getString("mode")) {
            "METRO" -> "Metro"
            "TELEFERICO" -> "Teleférico"
            "CORREDOR_SIT" -> "SIT"
            else -> "OMSA"
        }
        id to Line(id, line.getString("shortCode"), line.getString("nameEs"), mode,
            Color(android.graphics.Color.parseColor(line.getString("colorHex"))))
    }
    val stops = red.getJSONArray("stations").rows().mapIndexed { index, s ->
        val id = s.getString("id")
        val geo = s.getJSONObject("coordinates")
        Stop(index, id, s.getString("officialName"), s.optString("sector"), lines.getValue(s.getString("lineId")),
            geo.getDouble("lat"), geo.getDouble("lng"),
            s.getJSONObject("accessibility").optBoolean("stepFreeVerified"), id in contact)
    }
    val byId = stops.associateBy { it.id }
    private val aliases = mapOf("uasd" to "L1_AMIN_ABEL", "zona colonial" to "OMSA_EBUS_COLON",
        "los alcarrizos" to "T2_LOS_ALCARRIZOS", "plaza de la bandera" to "OMSA_27_PLAZA_BANDERA")
    private val keys = stops.associateWith { it.name.key() to it.sector.key() }
    fun search(text: String): List<Stop> {
        val k = text.key()
        if (k.isBlank()) return stops
        val line = lines.values.find { it.code.key() == k || it.id.key() == k }
        if (line != null) return stops.filter { it.line == line }
        return stops.mapNotNull { s ->
            val (name, sector) = keys.getValue(s)
            when {
                s.id == aliases[k] -> 0
                k == name -> 1
                name.startsWith(k) -> 2
                k in name -> 3
                k in sector -> 4
                else -> null
            }?.let { it to s }
        }.sortedBy { it.first }.map { it.second }
    }

    fun route(from: Stop, to: Stop, flags: Int): Route? {
        val row = JSONArray(read("r" + flags + "_" + from.index + ".json")).optJSONArray(to.index) ?: return null
        val path = row.getJSONArray(3)
        return Route(row.getInt(0), row.getInt(1), row.getBoolean(2),
            List(path.length()) { stops[path.getInt(it)] }, row.getJSONArray(4).strings().map(lines::getValue), row.getInt(5))
    }

    fun notice(now: ZonedDateTime) = service.getJSONArray("notices").rows().firstOrNull {
        !now.toInstant().isBefore(Instant.parse(it.getString("startsAt"))) && now.toInstant().isBefore(Instant.parse(it.getString("endsAt")))
    }

    fun schedule(now: ZonedDateTime): List<Service> {
        val day = when {
            now.toLocalDate().toString() in holidays || now.dayOfWeek == DayOfWeek.SUNDAY -> "sunday"
            now.dayOfWeek == DayOfWeek.SATURDAY -> "saturday"
            else -> "weekday"
        }
        val time = now.toLocalTime().toString().take(5)
        return service.getJSONArray("lines").rows().mapNotNull { info ->
            val line = lines.getValue(info.getString("lineId"))
            val hours = info.getJSONArray("hours").rows().find { day in it.getJSONArray("days").strings() } ?: return@mapNotNull null
            val special = line.mode in listOf("Metro","Teleférico") && notice(now)?.optString("id") == "horario-navidad-2026"
            val (start, end) = when {
                special && now.dayOfMonth in listOf(24,31) -> "05:30" to "20:00"
                special && now.dayOfMonth in listOf(1,25) -> "08:00" to if (line.mode == "Metro") "22:00" else "21:00"
                else -> hours.getString("open") to hours.getString("close")
            }
            val headway = info.optJSONArray("headways")?.rows()?.find {
                day in it.getJSONArray("days").strings() && time >= it.getString("from") && time < it.getString("to")
            }
            val open = time >= start && time < end
            val frequency = when {
                !open -> start
                special -> "Abierto"
                info.optBoolean("continuous") -> "Continuo"
                headway != null -> "~" + ceil(headway.getDouble("seconds") / 60).toInt() + " min"
                else -> end
            }
            Service(line, start, end, open, frequency)
        }
    }
}
