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
import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.location.LocationManagerCompat
import androidx.core.view.WindowCompat
import dev.chrisbanes.haze.*
import java.time.ZonedDateTime
import kotlinx.coroutines.*
import androidx.activity.viewModels
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import android.app.Application
import org.json.JSONArray
import org.json.JSONObject

class TravelSession(app: Application) : AndroidViewModel(app) {
    // La lectura de los recursos y del estado local no debe bloquear el primer fotograma.
    val loaded = viewModelScope.async(Dispatchers.IO) { Model(app) }
}

class MainActivity : ComponentActivity() {
    private val session: TravelSession by viewModels()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val loading = session.loaded
        setContent {
            val model by produceState<Model?>(null) { value = loading.await() }
            val active = model
            if (active != null) App(active)
            else Box(Modifier.fillMaxSize().background(if (isSystemInDarkTheme()) Color.Black else Color(0xfff2f2f7)),
                contentAlignment = Alignment.Center) {
                Image(painterResource(R.drawable.app_logo),"Movilízate RD",Modifier.size(76.dp).clip(RoundedCornerShape(20.dp)))
            }
        }
    }
}

enum class Sheet { Settings, Origin, Destination, StopInfo, TopUp, Ticket, NewCard, EditCard, Options, Timer, Details, Trip, Favorites, Fares }
data class CardEntry(val name: String, val balance: Long)
class Model(val ctx: Application) {
    val net = Network(ctx)
    val prefs = ctx.getSharedPreferences("travel", Context.MODE_PRIVATE)
    var tab by mutableIntStateOf(0)
    var sheet by mutableStateOf<Sheet?>(null)
    var chosen by mutableStateOf(net.stops.first())
    var theme by mutableIntStateOf(prefs.getInt("theme", 0))
    var solid by mutableStateOf(prefs.getBoolean("solid", false))
    var now by mutableStateOf(ZonedDateTime.now(sdZone))
    var services by mutableStateOf(net.schedule(now))
    var from by mutableStateOf(net.byId[prefs.getString("from", "")] ?: net.byId.getValue("T2_LOS_ALCARRIZOS"))
    var to by mutableStateOf(net.byId[prefs.getString("to", "")] ?: net.byId.getValue("L1_AMIN_ABEL"))
    var flags by mutableIntStateOf(prefs.getInt("flags", 0))
    var path by mutableStateOf(net.route(from, to, flags))
    var mapPath by mutableStateOf<Route?>(null)
    var focus by mutableStateOf<Stop?>(null)
    var trip by mutableStateOf<Route?>(null)
    var step by mutableIntStateOf(0)
    private val stored = JSONArray(prefs.getString("cards", "[]") ?: "[]")
    var cards by mutableStateOf(List(stored.length()) { i ->
        val item = stored.getJSONObject(i)
        CardEntry(item.getString("name"),item.getLong("balance"))
    })
        private set
    var current by mutableIntStateOf(prefs.getInt("current",0).coerceIn(0,cards.lastIndex.coerceAtLeast(0)))
        private set
    val card get() = cards.getOrNull(current)?.name.orEmpty()
    val cents get() = cards.getOrNull(current)?.balance ?: 0L
    var until by mutableLongStateOf(prefs.getLong("until", 0))
    var saved by mutableStateOf(prefs.getStringSet("saved", emptySet())?.toSet().orEmpty())
    var findLocation: ((Stop) -> Unit) -> Unit = {}
    val messages = mutableStateListOf<Pair<String, String>>()
    fun toast(text: String) = Toast.makeText(ctx, text, Toast.LENGTH_SHORT).show()
    fun refresh() {
        val updated = ZonedDateTime.now(sdZone)
        if (updated.toEpochSecond() / 60 != now.toEpochSecond() / 60) {
            services = net.schedule(updated)
        }
        now = updated
    }
    fun plan(a: Stop = from, b: Stop = to, options: Int = flags) {
        from = a
        to = b
        flags = options
        path = net.route(a,b,options)
        prefs.edit().putString("from", a.id).putString("to", b.id).putInt("flags", options).apply()
        mapPath = null
        focus = null
        sheet = null
        tab = 1
    }
    fun openStop(stop: Stop) {
        chosen = stop
        sheet = Sheet.StopInfo
    }
    fun selectCard(index: Int) {
        if (index !in cards.indices) return
        current = index
        prefs.edit().putInt("current",index).apply()
    }
    fun updateBalance(value: Long, name: String, add: Boolean) {
        val next = CardEntry(name,value)
        cards = if (add) cards + next else cards.toMutableList().also { it[current] = next }
        if (add) current = cards.lastIndex
        val data = JSONArray()
        cards.forEach { data.put(JSONObject().put("name",it.name).put("balance",it.balance)) }
        prefs.edit().putString("cards",data.toString()).putInt("current",current).apply()
    }
    fun timer(start: Boolean) {
        until = if (start) System.currentTimeMillis() + 90 * 60000L else 0
        prefs.edit().putLong("until", until).apply()
        refresh()
    }
    fun favoriteKey() = from.id + "|" + to.id + "|" + flags
    fun toggleFavorite() {
        val key = favoriteKey()
        saved = if (key in saved) saved - key else saved + key
        prefs.edit().putStringSet("saved", saved).apply()
    }
}

@Composable
private fun Location(model: Model) {
    val ctx = LocalContext.current
    var callback by remember { mutableStateOf<((Stop) -> Unit)?>(null) }
    var signal by remember { mutableStateOf<android.os.CancellationSignal?>(null) }
    DisposableEffect(Unit) { onDispose { signal?.cancel(); model.findLocation = {} } }
    fun find() {
        val manager = ctx.getSystemService(LocationManager::class.java)
        val provider = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)
            .firstOrNull { manager.isProviderEnabled(it) }
        if (provider == null) { model.toast("Activa la ubicación o elige una estación."); return }
        val request = callback
        signal?.cancel()
        signal = android.os.CancellationSignal()
        model.toast("Buscando la estación más cercana…")
        try {
            LocationManagerCompat.getCurrentLocation(manager, provider, signal,
                androidx.core.content.ContextCompat.getMainExecutor(ctx)) { loc ->
                if (loc == null) model.toast("No hay una ubicación disponible.")
                else {
                    val nearest = model.net.stops.minBy {
                        val d = FloatArray(1)
                        android.location.Location.distanceBetween(it.lat,it.lon,loc.latitude,loc.longitude,d)
                        d[0]
                    }
                    request?.invoke(nearest)
                }
            }
        } catch (_: SecurityException) { model.toast("Elige una estación manualmente.") }
    }
    val coarse = Manifest.permission.ACCESS_COARSE_LOCATION
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        if (it[coarse] == true) find() else model.toast("Sin ubicación. Elige una estación manualmente.")
    }
    SideEffect {
        model.findLocation = {
            callback = it
            if (ctx.checkSelfPermission(coarse) == PackageManager.PERMISSION_GRANTED) find()
            else launcher.launch(arrayOf(coarse, Manifest.permission.ACCESS_FINE_LOCATION))
        }
    }
}

@Composable
fun App(m: Model) {
    val dark = m.theme == 2 || (m.theme == 0 && isSystemInDarkTheme())
    val colors = if (dark) darkColorScheme(primary = Color(0xff59b4ff), background = Color.Black, surface = Color(0xff1c1c1e),
        onSurface = Color.White, onSurfaceVariant = Color(0xffb4b4bc)) else lightColorScheme(primary = Color(0xff0075e5),
        background = Color(0xfff2f2f7), surface = Color.White, onSurface = Color(0xff09090b), onSurfaceVariant = Color(0xff5c5c63))
    val view = LocalView.current
    SideEffect {
        WindowCompat.getInsetsController((view.context as Activity).window, view).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }
    Location(m)
    LaunchedEffect(Unit) { while (true) { m.refresh(); delay(15000) } }
    BackHandler(m.sheet == null && (m.tab != 0 || m.mapPath != null)) {
        if (m.tab == 0 && m.mapPath != null) { m.mapPath = null; m.tab = 1 } else m.tab = 0
    }
    val state = rememberHazeState()
    val holder = androidx.compose.runtime.saveable.rememberSaveableStateHolder()
    MaterialTheme(colorScheme = colors) {
        val useBlur = !m.solid && android.os.Build.VERSION.SDK_INT >= 31
        val mapGlass = if (useBlur && m.tab == 0) rememberGraphicsLayer() else null
        CompositionLocalProvider(LocalContentColor provides ink, LocalMapGlass provides mapGlass,
            LocalBlur provides if (useBlur && m.tab != 0) state else null) {
            Box(Modifier.fillMaxSize().background(colors.background).imePadding()) {
                if (m.tab == 0) MapScreen(m)
                else Box(Modifier.fillMaxSize().hazeSource(state).statusBarsPadding().navigationBarsPadding()) {
                    Box(Modifier.align(Alignment.TopCenter).widthIn(max = 680.dp).fillMaxSize()) {
                        Crossfade(m.tab, animationSpec = tween(165), label = "Pantalla") { tab ->
                            holder.SaveableStateProvider(tab) {
                                when (tab) {
                                    1 -> Planner(m)
                                    2 -> Wallet(m)
                                    3 -> Directory(m)
                                    4 -> Assistant(m)
                                }
                            }
                        }
                    }
                }
                if (!WindowInsets.isImeVisible) Box(Modifier.align(Alignment.BottomCenter).navigationBarsPadding()) {
                    Tabs(m.tab) { m.tab = it }
                }
                if (m.sheet != null) Sheets(m)
            }
        }
    }
}

@Composable fun Top(m: Model, title: String, leading: @Composable () -> Unit = {}) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp)) {
        Row(Modifier.fillMaxWidth().padding(top = 10.dp), horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically) {
            Box { leading() }
            CircleAction(Icons.Rounded.Settings, "Ajustes") { m.sheet = Sheet.Settings }
        }
        Text(title, fontWeight = FontWeight.Bold, fontSize = 34.sp, lineHeight = 40.sp,
            letterSpacing = (-1.2).sp, modifier = Modifier.padding(top = 12.dp, bottom = 16.dp))
    }
}
