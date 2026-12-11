/**
 * @file InstitutionalDossierModal.tsx
 * @description Entregable Técnico e Institucional completo para evaluación de EMT, OPRET, FITRAM y OPTIC:
 * 1. Reporte de Validación Geodésica con las 5 estaciones reales destacadas para confirmar + exportación JSON.
 * 2. Guía paso a paso para obtener y restringir la clave de Google Maps Platform (Android SHA-1, iOS, HTTP Referrers).
 * 3. Arquitectura espejo en Flutter (Dart + Riverpod + Drift/SQLite + google_maps_flutter + flutter_map) y estructura por capas.
 * 4. Cumplimiento Legal y Seguridad: Ley 172-13 (Privacidad por diseño), Normas NORTIC de OPTIC, Ley 5-13 (Discapacidad) y OWASP MASVS.
 * 5. Plan de Pruebas (Unitarias, Widgets, Integración, CI GitHub Actions) y Matriz de Riesgos y Pendientes (`TODO_VERIFICAR`).
 */

import React, { useState } from 'react';
import {
  CheckCircle2,
  Code2,
  Download,
  FileCheck2,
  KeyRound,
  Scale,
  ShieldAlert,
  X,
} from 'lucide-react';
import {
  OfficialTransitNetworkDataset,
  TransitStation,
} from '../data/officialTransitData';
import { StationValidationRecord } from '../lib/firebase';

interface InstitutionalDossierModalProps {
  isOpen: boolean;
  onClose: () => void;
  dataset: OfficialTransitNetworkDataset;
  onConfirmStationValidation: (
    station: TransitStation,
    status: 'CONFIRMED' | 'NEEDS_CORRECTION' | 'ACCESSIBILITY_ISSUE',
    notes: string
  ) => void;
  validationReports: StationValidationRecord[];
  lang: 'es' | 'en';
}

export const InstitutionalDossierModal: React.FC<InstitutionalDossierModalProps> = ({
  isOpen,
  onClose,
  dataset,
  onConfirmStationValidation,
  validationReports,
  lang,
}) => {
  const [activeSection, setActiveSection] = useState<
    'VALIDATION_5' | 'FLUTTER_ARCH' | 'GMP_KEYS' | 'COMPLIANCE' | 'TESTS_RISKS'
  >('VALIDATION_5');

  if (!isOpen) return null;

  const highlightedFiveStations = dataset.stations.filter(
    (s) => s.isHighlightedForValidation
  );

  const handleDownloadJsonSample = () => {
    const samplePayload = {
      schemaVersion: dataset.schemaVersion,
      lastVerifiedDate: dataset.lastVerifiedDate,
      fareRules: dataset.fareRules,
      highlighted5StationsForValidation: highlightedFiveStations,
    };
    const blob = new Blob([JSON.stringify(samplePayload, null, 2)], {
      type: 'application/json',
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'santo_domingo_sit_5_estaciones_validacion.json';
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div
      className="absolute inset-0 z-[1000] bg-black/70 backdrop-blur-sm flex items-end justify-center overflow-hidden"
      role="dialog"
      aria-modal="true"
      aria-label="Dossier Técnico e Institucional OPRET FITRAM OPTIC"
    >
      <div className="w-full bg-white dark:bg-[#1A1D24] border-t border-slate-200 dark:border-white/10 rounded-t-[28px] shadow-2xl overflow-hidden flex flex-col h-[92%] m3-sheet-enter">
        {/* Mobile Sheet Drag Handle */}
        <div className="flex justify-center pt-2.5 pb-1 bg-[#0F1115] shrink-0">
          <div className="w-10 h-1 rounded-full bg-white/25" />
        </div>
        {/* Cabecera del Dossier */}
        <div className="px-4 py-3 bg-[#0F1115] text-white flex items-center justify-between gap-3 border-b border-white/10 shrink-0">
          <div className="min-w-0">
            <span className="text-[10px] font-mono-tabular uppercase tracking-wider text-sky-400 block truncate">
              Entregable Institucional · EMT · OPRET · FITRAM
            </span>
            <h2 className="text-sm font-extrabold leading-snug truncate">
              {lang === 'es'
                ? 'Dossier Técnico y Validación (5)'
                : 'Technical Dossier & Validation (5)'}
            </h2>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Cerrar dossier institucional"
            className="min-h-[38px] min-w-[38px] shrink-0 rounded-2xl bg-white/10 hover:bg-white/20 text-slate-200 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Pestañas Internas del Dossier */}
        <div className="px-3 py-2 bg-slate-100 dark:bg-[#13161C] border-b border-slate-200 dark:border-white/10 flex items-center gap-1.5 overflow-x-auto no-scrollbar shrink-0">
          {[
            {
              id: 'VALIDATION_5',
              label: '1. Validación (5)',
              icon: FileCheck2,
            },
            {
              id: 'FLUTTER_ARCH',
              label: '2. Flutter & Fases',
              icon: Code2,
            },
            {
              id: 'GMP_KEYS',
              label: '3. Clave Google Maps',
              icon: KeyRound,
            },
            {
              id: 'COMPLIANCE',
              label: '4. Ley 172-13 & NORTIC',
              icon: Scale,
            },
            {
              id: 'TESTS_RISKS',
              label: '5. Pruebas & TODOs',
              icon: ShieldAlert,
            },
          ].map((tab) => {
            const Icon = tab.icon;
            const active = activeSection === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveSection(tab.id as any)}
                className={`min-h-[36px] px-3 py-1.5 rounded-full text-[11px] font-bold whitespace-nowrap shrink-0 flex items-center gap-1.5 m3-motion cursor-pointer ${
                  active
                    ? 'bg-[#0055A5] text-white'
                    : 'text-slate-700 dark:text-slate-300 hover:bg-slate-200 dark:hover:bg-white/10'
                }`}
              >
                <Icon className="w-3.5 h-3.5" />
                {tab.label}
              </button>
            );
          })}
        </div>

        {/* Contenido Scrollable */}
        <div className="p-4 overflow-y-auto overscroll-contain flex-1 min-h-0 pb-8 text-xs text-slate-700 dark:text-slate-300 leading-relaxed flex flex-col gap-4">
          {activeSection === 'VALIDATION_5' && (
            <div className="flex flex-col gap-3.5">
              <div className="flex flex-col gap-2.5">
                <div className="min-w-0">
                  <h3 className="text-sm font-extrabold text-slate-900 dark:text-white leading-snug">
                    Validación Geodésica (5 Estaciones Reales)
                  </h3>
                  <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-1">
                    Coordenadas reales sobre el trazado de Santo Domingo. Confirma cada nodo para registrar tu auditoría.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={handleDownloadJsonSample}
                  className="w-full justify-center shrink-0 min-h-[40px] px-4 py-2 rounded-2xl bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold flex items-center gap-1.5 active:scale-95 m3-motion cursor-pointer"
                >
                  <Download className="w-4 h-4" />
                  Descargar JSON de 5 Estaciones
                </button>
              </div>

              {/* Tarjetas Apiladas Material 3 (sin recorte horizontal) */}
              <div className="flex flex-col gap-2.5">
                {highlightedFiveStations.map((st) => {
                  const alreadyConfirmed = validationReports.some(
                    (r) => r.stationId === st.id && r.status === 'CONFIRMED'
                  );
                  return (
                    <div
                      key={st.id}
                      className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-slate-50/70 dark:bg-slate-800/40 p-3.5 flex flex-col gap-2.5"
                    >
                      <div className="flex items-start justify-between gap-2">
                        <div className="min-w-0">
                          <div className="font-bold text-sm text-slate-900 dark:text-white leading-snug">
                            {st.officialName}
                          </div>
                          <div className="text-[11px] text-slate-500 dark:text-slate-400">
                            {st.sector}
                          </div>
                        </div>
                        <span className="shrink-0 px-2 py-0.5 rounded-lg bg-slate-200/80 dark:bg-slate-700 text-slate-800 dark:text-slate-200 font-mono-tabular text-[11px] font-bold">
                          {st.lineId} · #{st.order}
                        </span>
                      </div>

                      <div className="grid grid-cols-2 gap-2 text-[11px] bg-white dark:bg-slate-900/70 p-2.5 rounded-xl border border-slate-200/70 dark:border-slate-800">
                        <div>
                          <div className="text-[10px] uppercase tracking-wider text-slate-400">
                            Coordenadas Reales
                          </div>
                          <div className="font-mono-tabular font-semibold text-slate-800 dark:text-slate-200 mt-0.5">
                            {st.coordinates.lat.toFixed(5)}, {st.coordinates.lng.toFixed(5)}
                          </div>
                        </div>
                        <div>
                          <div className="text-[10px] uppercase tracking-wider text-slate-400">
                            Dist. a la Vía
                          </div>
                          <div className="font-mono-tabular font-bold text-emerald-600 dark:text-emerald-400 mt-0.5">
                            {st.distanceToTrackMeters.toFixed(1)} m
                          </div>
                        </div>
                      </div>

                      <div className="text-[11px] text-slate-600 dark:text-slate-400 leading-snug">
                        <strong className="text-slate-700 dark:text-slate-300">Fuente:</strong>{' '}
                        {st.coordinateSource}
                      </div>

                      <button
                        type="button"
                        onClick={() =>
                          onConfirmStationValidation(
                            st,
                            'CONFIRMED',
                            'Coordenadas y distancia a la vía confirmadas en revisión técnica.'
                          )
                        }
                        className={`w-full min-h-[42px] px-3 py-2 rounded-xl text-xs font-bold flex items-center justify-center gap-1.5 active:scale-95 spring-transition ${
                          alreadyConfirmed
                            ? 'bg-emerald-600 text-white'
                            : 'bg-[#0055A5] text-white hover:bg-[#004488]'
                        }`}
                      >
                        <CheckCircle2 className="w-4 h-4" />
                        {alreadyConfirmed ? 'Coordenadas Confirmadas' : 'Confirmar Coordenadas'}
                      </button>
                    </div>
                  );
                })}
              </div>
            </div>
          )}

          {activeSection === 'FLUTTER_ARCH' && (
            <div className="flex flex-col gap-4">
              <h3 className="text-base font-bold text-slate-900 dark:text-white">
                Arquitectura Limpia en Flutter (Dart + Riverpod + Drift/SQLite) y Cronograma por Fases
              </h3>
              <p className="text-xs">
                Además de esta PWA funcional, la arquitectura móvil para compilación nativa Android (gama media-baja) e iOS sigue separación estricta en 3 capas (`data`, `domain`, `presentation`):
              </p>
              <pre className="p-4 rounded-2xl bg-slate-950 text-slate-100 font-mono text-xs overflow-x-auto leading-relaxed">
{`lib/
├── core/
│   ├── theme/brand_tokens.dart          # Archivo único de logos, fuentes y colores oficiales OPRET/FITRAM
│   ├── network/pinned_proxy_client.dart # Certificate pinning (SHA-256) hacia Cloudflare Worker / Firebase Proxy
│   └── accessibility/wcag_helper.dart   # Escalado dinámico de texto (100%-150%) y etiquetas TalkBack / VoiceOver
├── data/
│   ├── local_db/drift_transit_db.dart   # SQLite Offline-First (tablas: stations, lines, fare_rules, favorites)
│   ├── remote/remote_config_api.dart    # Sincronización delta de JSON oficial firmado (tarifas RD$20 / RD$35 y avisos)
│   └── repositories/transit_repo_impl.dart
├── domain/
│   ├── entities/                        # Modelos inmutables (TransitStation, FareRuleData, ComputedRoute)
│   └── usecases/
│       ├── compute_dijkstra_route.dart  # Motor de grafos local sin conexión
│       └── evaluate_sit_fare.dart       # Reglas como datos (Metro RD$20, tope integrado RD$35 y ventana de 90 min)
└── presentation/
    ├── providers/riverpod_providers.dart # StateNotifier / AsyncNotifier con persistencia de estado
    └── screens/
        ├── map_screen.dart              # google_maps_flutter + conmutador a flutter_map (OpenStreetMap)
        ├── route_planner_screen.dart    # Planificador con filtro Ley 5-13 (sin escalones)
        ├── fare_timer_90m_screen.dart   # Temporizador de 90 min y calculadora
        └── ai_assistant_screen.dart     # speech_to_text + flutter_tts + Proxy Gemini RAG`}
              </pre>

              <div className="grid grid-cols-1 gap-2.5 text-xs">
                <div className="p-3.5 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                  <div className="font-bold text-[#0055A5] dark:text-sky-400">
                    Fase 1 (Semanas 1–2)
                  </div>
                  <p className="mt-1">
                    Esquema JSON auditable, base local Drift/SQLite + IndexedDB, motor Dijkstra offline y validación de las 47 estaciones con OPRET/FITRAM.
                  </p>
                </div>
                <div className="p-3.5 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                  <div className="font-bold text-emerald-600 dark:text-emerald-400">
                    Fase 2 (Semanas 3–4)
                  </div>
                  <p className="mt-1">
                    Capa cartográfica dual (Google Maps Platform + OpenStreetMap fallback), rutas peatonales Routes API y temporizador de 90 minutos.
                  </p>
                </div>
                <div className="p-3.5 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                  <div className="font-bold text-amber-600 dark:text-amber-400">
                    Fase 3 (Semanas 5–6)
                  </div>
                  <p className="mt-1">
                    Proxy seguro hacia Gemini API con RAG estricto sobre JSON oficial, voz bidireccional, caché por dispositivo y degradación local sin red.
                  </p>
                </div>
                <div className="p-3.5 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                  <div className="font-bold text-purple-600 dark:text-purple-400">
                    Fase 4 (Semanas 7–8)
                  </div>
                  <p className="mt-1">
                    Auditoría OWASP MASVS, pruebas de accesibilidad TalkBack (Ley 5-13), certificación NORTIC con OPTIC y despliegue oficial.
                  </p>
                </div>
              </div>
            </div>
          )}

          {activeSection === 'GMP_KEYS' && (
            <div className="flex flex-col gap-4 break-words">
              <h3 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                Guía para Obtener y Restringir la Clave de Google Maps Platform
              </h3>
              <ol className="list-decimal list-inside flex flex-col gap-2.5 text-xs">
                <li>
                  <strong>Crear Proyecto en Google Cloud Console:</strong> Ingresa a{' '}
                  <code className="break-all">console.cloud.google.com/google/maps-apis/credentials</code> y habilita únicamente: <em>Maps JavaScript API</em>, <em>Maps SDK for Android</em>, <em>Maps SDK for iOS</em>, <em>Places API (New)</em> y <em>Routes API</em>.
                </li>
                <li>
                  <strong>Restricción para PWA Web (HTTP Referrers):</strong> Restringe la clave web únicamente a los dominios autorizados (ej. <code className="break-all">https://*.opret.gob.do/*</code> y el dominio de Cloud Run) e inyéctala como variable de entorno <code className="break-all">VITE_GOOGLE_MAPS_API_KEY</code>.
                </li>
                <li>
                  <strong>Restricción para Android (Nombre de Paquete + Huella SHA-1):</strong> En la clave de Android, agrega el paquete <code className="break-all">do.gob.opret.metrosd</code> y la huella digital del certificado de firma SHA-1 obtenida con:{' '}
                  <code className="break-all">keytool -list -v -keystore release-key.jks -alias metrosd</code>. Nunca incluyas la clave en el repositorio Git.
                </li>
                <li>
                  <strong>Protección de Cuota y Respaldo Automático:</strong> Configura alertas de presupuesto diario en GCP. Si la cuota diaria se alcanza, la aplicación conmuta automáticamente a la capa de respaldo <strong>OpenStreetMap</strong> sin dejar al ciudadano sin mapa.
                </li>
              </ol>
            </div>
          )}

          {activeSection === 'COMPLIANCE' && (
            <div className="grid grid-cols-1 gap-3 text-xs">
              <div className="p-4 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                <h4 className="font-bold text-slate-900 dark:text-white mb-1">
                  1. Ley 172-13 (Protección de Datos Personales RD)
                </h4>
                <p>
                  • Sin cuentas obligatorias: el ciudadano planifica rutas, usa el mapa y el temporizador de 90 min de forma 100% anónima.<br />
                  • Geolocalización efímera: solo se solicita al tocar <em>"Estación más cercana"</em> y se procesa en memoria mientras la app está abierta.<br />
                  • Cero comercialización o transferencia de datos a terceros.
                </p>
              </div>
              <div className="p-4 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                <h4 className="font-bold text-slate-900 dark:text-white mb-1">
                  2. Ley 5-13 sobre Discapacidad & WCAG 2.2 AA
                </h4>
                <p>
                  • Filtro dedicado de <strong>Rutas sin escalones</strong> (ascensores y rampas).<br />
                  • Soporte completo para lectores de pantalla (TalkBack / VoiceOver), botones táctiles ≥ 44x44px, escalado tipográfico hasta 150% y asistente por voz en tiempo real.
                </p>
              </div>
              <div className="p-4 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                <h4 className="font-bold text-slate-900 dark:text-white mb-1">
                  3. Normas NORTIC (OPTIC) A2, A3 y A6
                </h4>
                <p>
                  • Estandarización visual e institucional, datos abiertos del grafo de transporte en formato JSON documentado y aviso legal transparente sobre el estado de autorización de logotipos oficiales.
                </p>
              </div>
              <div className="p-4 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                <h4 className="font-bold text-slate-900 dark:text-white mb-1">
                  4. Seguridad OWASP MASVS
                </h4>
                <p>
                  • Ninguna clave de Gemini IA reside en el cliente; todas las llamadas pasan por el proxy en <code>server.ts</code> con límite por dispositivo.<br />
                  • Reglas Firestore endurecidas bajo los 8 Pilares Zero-Trust auditadas con ESLint.
                </p>
              </div>
            </div>
          )}

          {activeSection === 'TESTS_RISKS' && (
            <div className="flex flex-col gap-4 text-xs">
              <div>
                <h4 className="font-bold text-slate-900 dark:text-white mb-1">
                  Plan de Pruebas Automatizadas (Unitarias, Widgets, Integración y CI)
                </h4>
                <p>
                  • <strong>Pruebas Unitarias (`src/utils/transitEngine.test.ts`):</strong> Verifica cálculo exacto de RD$20 en rutas internas (L1, L2, L1↔L2) y del tope de RD$35 en rutas integradas SIT/T2, cronómetro de 90 minutos y motor de respaldo local en español dominicano.<br />
                  • <strong>CI con GitHub Actions:</strong> Ejecuta <code>npm run lint</code>, <code>npx eslint firestore.rules</code>, <code>npx tsx --test</code> y <code>npm run build</code> en cada Pull Request.
                </p>
              </div>

              <div>
                <h4 className="font-bold text-amber-600 dark:text-amber-400 mb-1">
                  Lista de Riesgos y Pendientes Marcados con `TODO_VERIFICAR` (Para Confirmar con OPRET / FITRAM / OPTIC)
                </h4>
                <ul className="list-disc list-inside flex flex-col gap-1.5">
                  <li>
                    <code>TODO_VERIFICAR_ACTIVOS</code>: Entrega formal por escrito del Manual de Marca OPRET/FITRAM y archivos vectoriales <code>.SVG</code> oficiales.
                  </li>
                  <li>
                    <code>TODO_VERIFICAR_L2C</code>: Fecha oficial de inicio de operación comercial con pasajeros de las 5 estaciones de la Extensión Línea 2C hacia Los Alcarrizos.
                  </li>
                  <li>
                    <code>TODO_VERIFICAR_ASCENSORES</code>: Endpoint o protocolo oficial de OPRET para conocer mantenimientos preventivos diarios de ascensores por estación (Ley 5-13).
                  </li>
                  <li>
                    <code>TODO_VERIFICAR_TARJETA</code>: Confirmar costo vigente del plástico de la tarjeta recargable SIT/Metro y protocolo electrónico de exención en nuevos torniquetes para Policía Nacional y FF.AA.
                  </li>
                </ul>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
