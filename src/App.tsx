/**
 * @license
 * SPDX-License-Identifier: Apache-2.0
 */

import React, { Component, ErrorInfo, ReactNode, useEffect, useMemo, useRef, useState } from 'react';
import {
  onAuthStateChanged,
  signInWithPopup,
  signOut,
  User as FirebaseUser,
} from 'firebase/auth';
import {
  AlertTriangle,
  CheckCircle2,
  Download,
  FileCheck2,
  Globe,
  ListTree,
  LogIn,
  LogOut,
  Map as MapIcon,
  MessageSquareText,
  Moon,
  Navigation,
  ShieldCheck,
  SlidersHorizontal,
  Sun,
  Type,
  ZoomIn,
  Wallet,
  X,
} from 'lucide-react';
import { BRAND_TOKENS } from './config/brandTokens';
import {
  OFFICIAL_TRANSIT_DATASET,
  OfficialTransitNetworkDataset,
  TransitLineId,
  TransitStation,
} from './data/officialTransitData';
import {
  calculateTransferWindowStatus,
  ComputedTransitRoute,
  computeOptimalRoute,
  findNearestStation,
  resolveOfflineAssistantQuery,
} from './utils/transitEngine';
import {
  applyServiceFares,
  loadCachedServiceData,
  refreshServiceData,
  ServiceData,
} from './data/serviceData';
import { answerFromHere, mentionsHere } from './utils/hereRouting';
import { AssistantSource, askAssistantServer } from './utils/assistantSource';
import {
  applyWalletTopUp,
  CrowdLevel,
  DEFAULT_FREQUENT_SHORTCUTS,
  FrequentShortcutRoute,
  INITIAL_WALLET_ACTIVITY,
  INITIAL_WALLET_CARDS,
  NfcScenarioId,
  processNfcTap,
  StationCommunityReport,
  TopUpOption,
  WalletActivityItem,
  WalletCard,
} from './utils/commuterUtils';
import {
  auth,
  createSavedRouteInFirestore,
  createStationValidationInFirestore,
  deleteSavedRouteFromFirestore,
  googleAuthProvider,
  SavedRouteRecord,
  StationValidationRecord,
  subscribeToUserSavedRoutes,
  subscribeToUserValidations,
} from './lib/firebase';
import { useOnlineStatus, usePWAInstall } from './hooks/usePWAInstall';
import { DualTransitMap } from './components/DualTransitMap';
import { RoutePlannerTab } from './components/RoutePlannerTab';
import { WalletHubTab } from './components/WalletHubTab';
import { NfcTapModal } from './components/NfcTapModal';
import { StationsDirectoryTab } from './components/StationsDirectoryTab';
import { AiAssistantTab, ChatMessage } from './components/AiAssistantTab';
import { InstitutionalDossierModal } from './components/InstitutionalDossierModal';
import {
  AndroidGestureBar,
  AndroidStatusBar,
} from './components/AndroidSystemChrome';

type AppTab = 'MAPA' | 'RUTA' | 'WALLET' | 'ESTACIONES' | 'ASISTENTE';

interface ErrorBoundaryProps {
  children: ReactNode;
}

interface ErrorBoundaryState {
  hasError: boolean;
  errorMessage: string;
}

class AppErrorBoundary extends Component<ErrorBoundaryProps, ErrorBoundaryState> {
  constructor(props: ErrorBoundaryProps) {
    super(props);
    this.state = { hasError: false, errorMessage: '' };
  }

  static getDerivedStateFromError(error: Error): ErrorBoundaryState {
    return {
      hasError: true,
      errorMessage: error.message || 'Error inesperado en la aplicación',
    };
  }

  componentDidCatch(error: Error, errorInfo: ErrorInfo) {
    console.error('AppErrorBoundary caught error:', error, errorInfo);
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="min-h-screen bg-slate-950 text-slate-100 flex items-center justify-center p-6">
          <div className="max-w-md w-full rounded-2xl border border-rose-500/40 bg-slate-900/90 p-6 shadow-2xl">
            <div className="flex items-center gap-2.5 text-rose-400 font-bold text-base mb-2">
              <AlertTriangle className="w-5 h-5" />
              Aviso de Resiliencia del Sistema
            </div>
            <p className="text-xs text-slate-300 leading-relaxed mb-4">
              Se detectó una excepción controlada. El modo local offline-first protege tus rutas y
              datos sin pérdida de estado.
            </p>
            <pre className="text-[11px] font-mono bg-slate-950 p-3 rounded-xl border border-slate-800 text-rose-300 overflow-x-auto mb-4">
              {this.state.errorMessage}
            </pre>
            <button
              type="button"
              onClick={() => this.setState({ hasError: false, errorMessage: '' })}
              className="w-full py-2.5 rounded-xl bg-sky-600 hover:bg-sky-500 text-white font-semibold text-xs transition-all active:scale-95 cursor-pointer"
            >
              Continuar en Modo Resiliente
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}

const STORAGE_KEYS = {
  STATE: 'sd_transit_app_state_v1',
  SAVED_ROUTES: 'sd_transit_saved_routes_v1',
  VALIDATIONS: 'sd_transit_station_validations_v1',
  CHAT_HISTORY: 'sd_transit_chat_history_v1',
  WALLET_CARDS: 'sd_transit_wallet_cards_v1',
  WALLET_ACTIVITY: 'sd_transit_wallet_activity_v1',
  COMMUNITY_REPORTS: 'sd_transit_community_reports_v1',
  FREQUENT_SHORTCUTS: 'sd_transit_frequent_shortcuts_v1',
};

function loadInitialLocalState() {
  try {
    const raw = localStorage.getItem(STORAGE_KEYS.STATE);
    if (!raw) return null;
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

export default function App() {
  const persisted = useMemo(() => loadInitialLocalState(), []);

  const [baseDataset, setDataset] = useState<OfficialTransitNetworkDataset>(OFFICIAL_TRANSIT_DATASET);
  const [serviceData, setServiceData] = useState<ServiceData | null>(() =>
    loadCachedServiceData(OFFICIAL_TRANSIT_DATASET)
  );
  const dataset = useMemo(
    () => applyServiceFares(baseDataset, serviceData),
    [baseDataset, serviceData]
  );
  const serviceDataRef = useRef(serviceData);
  serviceDataRef.current = serviceData;
  const [activeTab, setActiveTab] = useState<AppTab>(() => {
    const tab = persisted?.activeTab;
    if (tab === 'TARIFAS') return 'WALLET';
    if (
      tab === 'MAPA' ||
      tab === 'RUTA' ||
      tab === 'WALLET' ||
      tab === 'ESTACIONES' ||
      tab === 'ASISTENTE'
    ) {
      return tab;
    }
    return 'MAPA';
  });
  const [walletSubTab, setWalletSubTab] = useState<'CARDS' | 'FARES'>('CARDS');
  const [isNfcModalOpen, setIsNfcModalOpen] = useState<boolean>(false);

  const [walletCards, setWalletCards] = useState<WalletCard[]>(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.WALLET_CARDS);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed) && parsed.length > 0) return parsed;
      }
    } catch {
      // ignore
    }
    return INITIAL_WALLET_CARDS;
  });
  const [selectedCardId, setSelectedCardId] = useState<string>(
    () => walletCards[0]?.id || INITIAL_WALLET_CARDS[0].id
  );
  const [walletActivity, setWalletActivity] = useState<WalletActivityItem[]>(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.WALLET_ACTIVITY);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed)) return parsed;
      }
    } catch {
      // ignore
    }
    return INITIAL_WALLET_ACTIVITY;
  });

  const [communityReports, setCommunityReports] = useState<
    Record<string, StationCommunityReport>
  >(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.COMMUNITY_REPORTS);
      if (raw) return JSON.parse(raw);
    } catch {
      // ignore
    }
    return {};
  });

  const [frequentShortcuts, setFrequentShortcuts] = useState<FrequentShortcutRoute[]>(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.FREQUENT_SHORTCUTS);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed) && parsed.length === 3) return parsed;
      }
    } catch {
      // ignore
    }
    return DEFAULT_FREQUENT_SHORTCUTS;
  });

  const [isDark, setIsDark] = useState<boolean>(
    persisted?.isDark !== undefined ? persisted.isDark : true
  );
  const [lang, setLang] = useState<'es' | 'en'>(persisted?.lang || 'es');
  const [fontScale, setFontScale] = useState<100 | 115 | 130>(persisted?.fontScale || 100);
  const [largeClear, setLargeClear] = useState<boolean>(Boolean(persisted?.largeClear));
  const [mapProvider, setMapProvider] = useState<'GOOGLE_MAPS' | 'OSM_FALLBACK'>(
    persisted?.mapProvider || 'GOOGLE_MAPS'
  );

  // Map & Route state preserved across tabs
  const [selectedLineFilter, setSelectedLineFilter] = useState<TransitLineId | 'ALL'>(
    (persisted?.selectedLineFilter as TransitLineId | 'ALL') || 'ALL'
  );
  const [selectedStationId, setSelectedStationId] = useState<string>(
    persisted?.selectedStationId || 'L1_JUAN_PABLO_DUARTE'
  );
  const [isStationSheetOpen, setIsStationSheetOpen] = useState<boolean>(false);
  const validStationIds = useMemo(
    () => new Set(OFFICIAL_TRANSIT_DATASET.stations.map((s) => s.id)),
    []
  );

  const initialOriginId =
    persisted?.originId && validStationIds.has(persisted.originId)
      ? persisted.originId
      : 'T2_LOS_ALCARRIZOS';

  const initialDestinationId =
    persisted?.destinationId && validStationIds.has(persisted.destinationId)
      ? persisted.destinationId
      : 'L1_CENTRO_DE_LOS_HEROES';

  const [originId, setOriginId] = useState<string>(initialOriginId);
  const [destinationId, setDestinationId] = useState<string>(initialDestinationId);
  const [requireStepFree, setRequireStepFree] = useState<boolean>(
    Boolean(persisted?.requireStepFree)
  );
  const [includeBusCorridor, setIncludeBusCorridor] = useState<boolean>(
    Boolean(persisted?.includeBusCorridor)
  );
  const [activeRoute, setActiveRoute] = useState<ComputedTransitRoute | null>(() =>
    computeOptimalRoute(
      initialOriginId,
      initialDestinationId,
      {
        requireStepFree: Boolean(persisted?.requireStepFree),
        includeBusCorridor: Boolean(persisted?.includeBusCorridor),
      },
      OFFICIAL_TRANSIT_DATASET
    )
  );

  // Ruta que el usuario pidió ver en el mapa ("Ver en mapa"); sin ella el mapa muestra solo la red
  const [routeOnMap, setRouteOnMap] = useState<ComputedTransitRoute | null>(null);
  const [isLocating, setIsLocating] = useState<boolean>(false);

  // 90-minute transfer window timer
  const [timerStartedAtMs, setTimerStartedAtMs] = useState<number | null>(
    persisted?.timerStartedAtMs || null
  );
  const [nowMs, setNowMs] = useState<number>(Date.now());

  // Geolocation (on-demand only per Law 172-13)
  const [userLocation, setUserLocation] = useState<{ lat: number; lng: number } | null>(null);

  // Modals & Mobile Settings Sheet
  const [isDossierOpen, setIsDossierOpen] = useState<boolean>(false);
  const [isPrivacyModalOpen, setIsPrivacyModalOpen] = useState<boolean>(false);
  const [isMobileSettingsOpen, setIsMobileSettingsOpen] = useState<boolean>(false);
  const [validationStationModal, setValidationStationModal] = useState<TransitStation | null>(null);
  const [validationNotes, setValidationNotes] = useState<string>('');
  const [validationStatus, setValidationStatus] = useState<
    'CONFIRMED' | 'NEEDS_CORRECTION' | 'ACCESSIBILITY_ISSUE'
  >('CONFIRMED');
  const [toastBanner, setToastBanner] = useState<string | null>(null);

  // Auth & Firestore + Offline-first local fallback
  const [currentUser, setCurrentUser] = useState<FirebaseUser | null>(null);
  const [savedRoutes, setSavedRoutes] = useState<SavedRouteRecord[]>(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.SAVED_ROUTES);
      if (raw) {
        const parsed: SavedRouteRecord[] = JSON.parse(raw);
        return parsed.map((r) => ({
          ...r,
          originStationId:
            r.originStationId === 'L2C_LOS_ALCARRIZOS' ? 'T2_LOS_ALCARRIZOS' : r.originStationId,
        }));
      }
    } catch {
      // ignore
    }
    return [
      {
        id: 'default_alcarrizos_heroes',
        userId: 'local_offline',
        label: 'Los Alcarrizos (T2) → Centro de los Héroes (L1)',
        originStationId: 'T2_LOS_ALCARRIZOS',
        destinationStationId: 'L1_CENTRO_DE_LOS_HEROES',
        requireStepFree: false,
        includeBusCorridor: false,
        estimatedFareDOP: 35,
      },
      {
        id: 'default_mama_tingo_kennedy',
        userId: 'local_offline',
        label: 'Mamá Tingó → Juan Pablo Duarte (Solo Metro)',
        originStationId: 'L1_MAMA_TINGO',
        destinationStationId: 'L1_JUAN_PABLO_DUARTE',
        requireStepFree: true,
        includeBusCorridor: false,
        estimatedFareDOP: 20,
      },
    ];
  });

  const [validationReports, setValidationReports] = useState<StationValidationRecord[]>(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.VALIDATIONS);
      if (raw) return JSON.parse(raw);
    } catch {
      // ignore
    }
    return [];
  });

  // AI Assistant state
  const [chatMessages, setChatMessages] = useState<ChatMessage[]>(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.CHAT_HISTORY);
      if (raw) return JSON.parse(raw);
    } catch {
      // ignore
    }
    return [
      {
        id: 'welcome_msg',
        role: 'assistant',
        text: '¡Saludos! Soy el Asistente Oficial de Movilidad del Metro y Teleférico de Santo Domingo. Pregúntame cómo llegar entre estaciones (ej. "¿Cómo llego de Los Alcarrizos al Centro de los Héroes?"), sobre la tarifa oficial (RD$20 en Metro y Teleférico, tope de RD$35 al combinar con autobuses en 90 minutos), o sobre ascensores y accesibilidad.',
        timestamp: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
        modelUsed: 'RAG Oficial OPRET/FITRAM',
      },
    ];
  });
  const [isSendingAi, setIsSendingAi] = useState<boolean>(false);
  const [isSpeakingTts, setIsSpeakingTts] = useState<boolean>(false);

  const isOnline = useOnlineStatus();
  const { isInstallable, install } = usePWAInstall();

  const selectedStation = useMemo(
    () =>
      dataset.stations.find((s) => s.id === selectedStationId) ||
      dataset.stations[0] ||
      null,
    [dataset, selectedStationId]
  );

  const nearestStationInfo = useMemo(() => {
    if (!userLocation) return null;
    return findNearestStation(userLocation.lat, userLocation.lng, dataset);
  }, [dataset, userLocation]);

  const transferTimerStatus = useMemo(
    () => calculateTransferWindowStatus(timerStartedAtMs, nowMs, 90),
    [timerStartedAtMs, nowMs]
  );

  // Sync theme & font scale on root HTML element
  useEffect(() => {
    const html = document.documentElement;
    if (isDark) {
      html.classList.add('dark');
      html.classList.remove('light');
    } else {
      html.classList.add('light');
      html.classList.remove('dark');
    }
    html.style.fontSize = `${largeClear ? Math.max(fontScale, 130) : fontScale}%`;
    html.classList.toggle('large-clear', largeClear);
  }, [isDark, fontScale, largeClear]);

  // Persist app state to localStorage
  useEffect(() => {
    try {
      localStorage.setItem(
        STORAGE_KEYS.STATE,
        JSON.stringify({
          activeTab,
          isDark,
          lang,
          fontScale,
          largeClear,
          mapProvider,
          selectedLineFilter,
          selectedStationId,
          originId,
          destinationId,
          requireStepFree,
          includeBusCorridor,
          timerStartedAtMs,
        })
      );
    } catch {
      // ignore quota errors
    }
  }, [
    activeTab,
    isDark,
    lang,
    fontScale,
    largeClear,
    mapProvider,
    selectedLineFilter,
    selectedStationId,
    originId,
    destinationId,
    requireStepFree,
    includeBusCorridor,
    timerStartedAtMs,
  ]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.SAVED_ROUTES, JSON.stringify(savedRoutes));
    } catch {
      // ignore
    }
  }, [savedRoutes]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.VALIDATIONS, JSON.stringify(validationReports));
    } catch {
      // ignore
    }
  }, [validationReports]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.CHAT_HISTORY, JSON.stringify(chatMessages.slice(-20)));
    } catch {
      // ignore
    }
  }, [chatMessages]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.WALLET_CARDS, JSON.stringify(walletCards));
    } catch {
      // ignore
    }
  }, [walletCards]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.WALLET_ACTIVITY, JSON.stringify(walletActivity.slice(0, 30)));
    } catch {
      // ignore
    }
  }, [walletActivity]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.COMMUNITY_REPORTS, JSON.stringify(communityReports));
    } catch {
      // ignore
    }
  }, [communityReports]);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEYS.FREQUENT_SHORTCUTS, JSON.stringify(frequentShortcuts));
    } catch {
      // ignore
    }
  }, [frequentShortcuts]);

  // Listen for custom line filter events from DualTransitMap
  useEffect(() => {
    const handleLineFilter = (e: Event) => {
      const customEvent = e as CustomEvent<TransitLineId | 'ALL'>;
      if (customEvent.detail) {
        setSelectedLineFilter(customEvent.detail);
      }
    };
    window.addEventListener('select-line-filter', handleLineFilter);
    return () => window.removeEventListener('select-line-filter', handleLineFilter);
  }, []);

  // Recompute activeRoute when origin/destination/options change
  useEffect(() => {
    const computed = computeOptimalRoute(
      originId,
      destinationId,
      {
        requireStepFree,
        includeBusCorridor,
      },
      dataset
    );
    if (computed) {
      setActiveRoute(computed);
    }
  }, [dataset, originId, destinationId, requireStepFree, includeBusCorridor]);

  // Tick timer when 90-min window is active
  useEffect(() => {
    if (!timerStartedAtMs) return;
    const interval = setInterval(() => setNowMs(Date.now()), 1000);
    return () => clearInterval(interval);
  }, [timerStartedAtMs]);

  // Remote config sync (/api/config) with offline fallback
  useEffect(() => {
    fetch('/api/config')
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (data?.dataset?.stations?.length) {
          setDataset(data.dataset);
        }
      })
      .catch(() => {
        // Offline-first fallback uses bundled OFFICIAL_TRANSIT_DATASET
      });
  }, []);

  // servicio.json (el mismo de la app de iOS): al abrir, al volver la red y cada 15 minutos
  useEffect(() => {
    let cancelled = false;
    const check = () => {
      refreshServiceData(serviceDataRef.current, OFFICIAL_TRANSIT_DATASET).then((fresh) => {
        if (fresh && !cancelled) setServiceData(fresh);
      });
    };
    check();
    const interval = setInterval(check, 15 * 60 * 1000);
    window.addEventListener('online', check);
    return () => {
      cancelled = true;
      clearInterval(interval);
      window.removeEventListener('online', check);
    };
  }, []);

  // Firebase Auth & Firestore real-time subscriptions
  useEffect(() => {
    let unsubRoutes: (() => void) | null = null;
    let unsubValidations: (() => void) | null = null;

    const unsubAuth = onAuthStateChanged(auth, (user) => {
      setCurrentUser(user);
      if (unsubRoutes) {
        unsubRoutes();
        unsubRoutes = null;
      }
      if (unsubValidations) {
        unsubValidations();
        unsubValidations = null;
      }

      if (user) {
        unsubRoutes = subscribeToUserSavedRoutes(user.uid, (cloudRoutes) => {
          if (cloudRoutes.length > 0) {
            setSavedRoutes(cloudRoutes);
          }
        });
        unsubValidations = subscribeToUserValidations(user.uid, (cloudReports) => {
          if (cloudReports.length > 0) {
            setValidationReports(cloudReports);
          }
        });
      }
    });

    return () => {
      unsubAuth();
      if (unsubRoutes) unsubRoutes();
      if (unsubValidations) unsubValidations();
    };
  }, []);

  const showToast = (msg: string) => {
    setToastBanner(msg);
    setTimeout(() => {
      setToastBanner((prev) => (prev === msg ? null : prev));
    }, 4000);
  };

  /** Pide la ubicación solo al usarla (Ley 172-13). Sin permiso o sin señal no se inventan coordenadas. */
  const requestUserLocation = (): Promise<{ lat: number; lng: number } | null> =>
    new Promise((resolve) => {
      if (!navigator.geolocation) {
        showToast(
          lang === 'es'
            ? 'Geolocalización no disponible en este navegador.'
            : 'Geolocation not supported in this browser.'
        );
        resolve(null);
        return;
      }
      setIsLocating(true);
      navigator.geolocation.getCurrentPosition(
        (pos) => {
          const coords = { lat: pos.coords.latitude, lng: pos.coords.longitude };
          setUserLocation(coords);
          setIsLocating(false);
          resolve(coords);
        },
        () => {
          setIsLocating(false);
          showToast(
            lang === 'es'
              ? 'No se pudo obtener tu ubicación (permiso desactivado o sin señal).'
              : "Couldn't get your location (permission off or no signal)."
          );
          resolve(null);
        },
        { enableHighAccuracy: true, timeout: 8000, maximumAge: 60_000 }
      );
    });

  const handleRequestUserLocation = async () => {
    const coords = await requestUserLocation();
    if (!coords) return;
    const nearest = findNearestStation(coords.lat, coords.lng, dataset);
    if (nearest) {
      setSelectedStationId(nearest.station.id);
      setIsStationSheetOpen(true);
      showToast(
        lang === 'es'
          ? `Estación más cercana: ${nearest.station.officialName} (${nearest.distanceMeters} m)`
          : `Nearest station: ${nearest.station.officialName} (${nearest.distanceMeters} m)`
      );
    }
  };

  const handleUseNearestAsOrigin = async () => {
    const coords = await requestUserLocation();
    if (!coords) return;
    const nearest = findNearestStation(coords.lat, coords.lng, dataset, requireStepFree);
    if (!nearest) return;
    setOriginId(nearest.station.id);
    showToast(
      lang === 'es'
        ? `Origen: ${nearest.station.officialName} · ~${nearest.distanceMeters} m (${nearest.walkingMinutes} min a pie)`
        : `Origin: ${nearest.station.officialName} · ~${nearest.distanceMeters} m (${nearest.walkingMinutes} min walk)`
    );
  };

  const handleSaveRoute = async (label: string, route: ComputedTransitRoute) => {
    const newRecord: SavedRouteRecord = {
      id: `local_${Date.now()}`,
      userId: currentUser?.uid || 'local_offline',
      label,
      originStationId: route.origin.id,
      destinationStationId: route.destination.id,
      requireStepFree,
      includeBusCorridor,
      estimatedFareDOP: route.fareDOP,
    };

    setSavedRoutes((prev) => [newRecord, ...prev]);
    showToast(
      lang === 'es'
        ? `Ruta guardada: ${label} (RD$${route.fareDOP})`
        : `Route saved: ${label} (RD$${route.fareDOP})`
    );

    if (currentUser) {
      await createSavedRouteInFirestore({
        userId: currentUser.uid,
        label,
        originStationId: route.origin.id,
        destinationStationId: route.destination.id,
        requireStepFree,
        includeBusCorridor,
        estimatedFareDOP: route.fareDOP,
      });
    }
  };

  const handleDeleteSavedRoute = async (routeId: string) => {
    setSavedRoutes((prev) => prev.filter((r) => r.id !== routeId));
    if (currentUser && !routeId.startsWith('local_') && !routeId.startsWith('default_')) {
      await deleteSavedRouteFromFirestore(routeId);
    }
  };

  const handleConfirmStationValidation = async (
    station: TransitStation,
    status: 'CONFIRMED' | 'NEEDS_CORRECTION' | 'ACCESSIBILITY_ISSUE',
    notes: string
  ) => {
    const record: StationValidationRecord = {
      id: `local_val_${Date.now()}`,
      userId: currentUser?.uid || 'local_auditor',
      stationId: station.id,
      stationName: station.officialName,
      verifiedLat: station.coordinates.lat,
      verifiedLng: station.coordinates.lng,
      distanceToTrackMeters: station.distanceToTrackMeters,
      status,
      notes,
    };

    setValidationReports((prev) => [
      record,
      ...prev.filter((r) => r.stationId !== station.id),
    ]);

    showToast(
      lang === 'es'
        ? `Reporte geodésico registrado para Estación ${station.officialName}`
        : `Geodesic report recorded for ${station.officialName} Station`
    );

    if (currentUser) {
      await createStationValidationInFirestore({
        userId: currentUser.uid,
        stationId: station.id,
        stationName: station.officialName,
        verifiedLat: station.coordinates.lat,
        verifiedLng: station.coordinates.lng,
        distanceToTrackMeters: station.distanceToTrackMeters,
        status,
        notes,
      });
    }
  };

  const handleSpeakText = async (text: string) => {
    if (isSpeakingTts) return;
    setIsSpeakingTts(true);

    try {
      const response = await fetch('/api/ai/tts', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text }),
      });

      if (response.ok) {
        const data = await response.json();
        if (data?.audioBase64) {
          const binaryString = atob(data.audioBase64);
          const len = binaryString.length;
          const bytes = new Uint8Array(len);
          for (let i = 0; i < len; i++) {
            bytes[i] = binaryString.charCodeAt(i);
          }
          const audioCtx = new (window.AudioContext ||
            (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext)({
            sampleRate: 24000,
          });
          const int16 = new Int16Array(bytes.buffer);
          const audioBuffer = audioCtx.createBuffer(1, int16.length, 24000);
          const channelData = audioBuffer.getChannelData(0);
          for (let i = 0; i < int16.length; i++) {
            channelData[i] = int16[i] / 32768.0;
          }
          const source = audioCtx.createBufferSource();
          source.buffer = audioBuffer;
          source.connect(audioCtx.destination);
          source.onended = () => {
            setIsSpeakingTts(false);
            audioCtx.close().catch(() => {});
          };
          source.start(0);
          return;
        }
      }
    } catch {
      // Fallback to browser Web Speech Synthesis below
    }

    if ('speechSynthesis' in window) {
      window.speechSynthesis.cancel();
      const utterance = new SpeechSynthesisUtterance(text);
      utterance.lang = lang === 'es' ? 'es-DO' : 'en-US';
      utterance.onend = () => setIsSpeakingTts(false);
      utterance.onerror = () => setIsSpeakingTts(false);
      window.speechSynthesis.speak(utterance);
    } else {
      setIsSpeakingTts(false);
    }
  };

  const handleSendAiMessage = async (
    text: string,
    mode: 'fast' | 'search' | 'maps'
  ): Promise<void> => {
    const timestamp = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const userMessage: ChatMessage = {
      id: `user_${Date.now()}`,
      role: 'user',
      text,
      timestamp,
    };

    setChatMessages((prev) => [...prev, userMessage]);
    setIsSendingAi(true);

    const now = () => new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const pushAssistant = (
      replyText: string,
      source: AssistantSource,
      matchedRoute: ComputedTransitRoute | null,
      extra: Partial<ChatMessage> = {}
    ) =>
      setChatMessages((prev) => [
        ...prev,
        {
          id: `ai_${source.source}_${Date.now()}`,
          role: 'assistant',
          text: replyText,
          timestamp: now(),
          source,
          modelUsed: source.model,
          matchedRoute,
          ...extra,
        },
      ]);

    try {
      // "Desde donde estoy…": la ubicación se pide solo para esta pregunta y la ruta sale del motor local
      if (mentionsHere(text)) {
        const coords = await requestUserLocation();
        const nearest = coords
          ? findNearestStation(coords.lat, coords.lng, dataset, requireStepFree)
          : null;
        const here = answerFromHere({ query: text, nearest, dataset, lang, requireStepFree });
        if (here) {
          pushAssistant(here.replyText, { source: 'local', usedLocation: Boolean(nearest) }, here.matchedRoute);
          return;
        }
      }

      // El motor local siempre calcula primero: rutas y tarifas exactas aunque Gemini falle
      const localMatch = resolveOfflineAssistantQuery(text, dataset);
      const result = await askAssistantServer(
        { message: text, mode, userLocation },
        { isOnline: () => isOnline }
      );
      if (result.ok) {
        pushAssistant(result.data.reply || localMatch.replyText, result.source, localMatch.matchedRoute, {
          groundingLinks: result.source.source === 'gemini' ? result.data.groundingLinks || [] : [],
        });
      } else {
        pushAssistant(localMatch.replyText, { source: 'local', reason: result.reason }, localMatch.matchedRoute);
      }
    } finally {
      setIsSendingAi(false);
    }
  };

  const handleGoogleSignIn = async () => {
    try {
      await signInWithPopup(auth, googleAuthProvider);
      showToast(
        lang === 'es'
          ? 'Sesión iniciada: tus rutas y validaciones se sincronizan con Firestore.'
          : 'Signed in: your routes and validations are synced with Firestore.'
      );
    } catch {
      showToast(
        lang === 'es'
          ? 'Continuando en modo sin cuenta (Ley 172-13).'
          : 'Continuing in account-free mode (Law 172-13).'
      );
    }
  };

  const handleGoogleSignOut = async () => {
    await signOut(auth);
    showToast(lang === 'es' ? 'Sesión cerrada.' : 'Signed out.');
  };

  const cycleFontScale = () => {
    setFontScale((prev) => (prev === 100 ? 115 : prev === 115 ? 130 : 100));
  };

  const selectedWalletCard = useMemo(
    () => walletCards.find((c) => c.id === selectedCardId) || walletCards[0] || null,
    [walletCards, selectedCardId]
  );

  const handleSimulateNfcTap = (scenario: NfcScenarioId) => {
    const stationName = selectedStation?.officialName || 'Juan Pablo Duarte';
    const result = processNfcTap(walletCards, selectedCardId, scenario, stationName);
    if (result.success) {
      setWalletCards(result.updatedCards);
      if (result.activity) {
        setWalletActivity((prev) => [result.activity!, ...prev]);
      }
      if (result.shouldStart90MinTimer) {
        setTimerStartedAtMs(Date.now());
        showToast(
          lang === 'es'
            ? `Pago NFC RD$${result.chargedDOP} validado · Ventana SIT de 90 min activada.`
            : `RD$${result.chargedDOP} NFC payment validated · 90-min SIT window started.`
        );
      } else {
        showToast(
          lang === 'es'
            ? result.chargedDOP === 0
              ? 'Transbordo gratuito (RD$0) validado por NFC.'
              : `Pago NFC RD$${result.chargedDOP}.00 validado en torniquete.`
            : `NFC payment RD$${result.chargedDOP}.00 validated.`
        );
      }
    }
    return {
      success: result.success,
      errorEs: result.errorEs,
      chargedDOP: result.chargedDOP,
      shouldStart90MinTimer: result.shouldStart90MinTimer,
    };
  };

  const handleWalletTopUp = (cardId: string, option: TopUpOption) => {
    const { updatedCards, activity } = applyWalletTopUp(walletCards, cardId, option);
    setWalletCards(updatedCards);
    if (activity) {
      setWalletActivity((prev) => [activity, ...prev]);
    }
    showToast(
      lang === 'es'
        ? `Recarga acreditada: +RD$${option.creditedDOP}.00 (${option.label}).`
        : `Top-up credited: +RD$${option.creditedDOP}.00 (${option.label}).`
    );
  };

  const handleAddLinkedCard = (newCard: WalletCard) => {
    setWalletCards((prev) => [newCard, ...prev]);
    setSelectedCardId(newCard.id);
    showToast(
      lang === 'es'
        ? `Tarjeta vinculada a tu Billetera SIT: ${newCard.title}`
        : `Card linked to SIT Wallet: ${newCard.title}`
    );
  };

  const handleReportStationCondition = (
    stationId: string,
    update: { crowdOverride?: CrowdLevel; elevatorIssue?: boolean }
  ) => {
    setCommunityReports((prev) => {
      const existing = prev[stationId] || {
        stationId,
        reportedAt: new Date().toISOString(),
      };
      return {
        ...prev,
        [stationId]: {
          ...existing,
          ...update,
          reportedAt: new Date().toISOString(),
        },
      };
    });
    showToast(
      lang === 'es'
        ? 'Reporte ciudadano actualizado localmente.'
        : 'Commuter status report saved locally.'
    );
  };

  const handleUpdateFrequentShortcut = (
    id: FrequentShortcutRoute['id'],
    newOriginId: string,
    newDestinationId: string
  ) => {
    setFrequentShortcuts((prev) =>
      prev.map((sc) =>
        sc.id === id
          ? { ...sc, originId: newOriginId, destinationId: newDestinationId }
          : sc
      )
    );
    showToast(
      lang === 'es'
        ? `Atajo "${id}" actualizado para acceso offline.`
        : `"${id}" shortcut updated for offline access.`
    );
  };

  const navItems: {
    id: AppTab;
    labelEs: string;
    labelEn: string;
    testId: string;
    icon: React.ComponentType<{ className?: string }>;
  }[] = [
    { id: 'MAPA', labelEs: 'Mapa', labelEn: 'Map', testId: 'nav-tab-mapa', icon: MapIcon },
    { id: 'RUTA', labelEs: 'Rutas', labelEn: 'Routes', testId: 'nav-tab-ruta', icon: Navigation },
    { id: 'WALLET', labelEs: 'Wallet', labelEn: 'Wallet', testId: 'nav-tab-wallet', icon: Wallet },
    {
      id: 'ESTACIONES',
      labelEs: 'Estaciones',
      labelEn: 'Stations',
      testId: 'nav-tab-estaciones',
      icon: ListTree,
    },
    {
      id: 'ASISTENTE',
      labelEs: 'IA SD',
      labelEn: 'AI SD',
      testId: 'nav-tab-asistente',
      icon: MessageSquareText,
    },
  ];

  return (
    <AppErrorBoundary>
      {/* Escenario de Escritorio Minimalista Oscuro + Marco Simulado Google Pixel (oculto en <= 500px) */}
      <div className="pixel-stage">
        <div className="pixel-device-shell" data-testid="pixel-device-shell">
          {/* Botones físicos laterales simulados (Encendido + Volumen) */}
          <div className="pixel-hw-btn-power" aria-hidden="true" />
          <div className="pixel-hw-btn-vol" aria-hidden="true" />

          {/* Pantalla Interactiva 100% Edge-to-Edge — Caja Rígida Flex Column OLED */}
          <div
            className={`pixel-screen ${
              isDark
                ? 'bg-[#07090E] text-slate-100'
                : 'bg-[#F4F6FA] text-slate-900'
            }`}
            data-testid="pixel-screen"
          >
            {/* Cámara frontal Punch-Hole centrada arriba (solo escritorio) */}
            <div className="pixel-punch-hole" aria-hidden="true" />

            {/* Barra de Estado Android Puro (AST Santo Domingo + 5G + Wi-Fi + Batería) */}
            {activeTab === 'MAPA' ? (
              <div className="absolute top-0 inset-x-0 z-[450]">
                <AndroidStatusBar
                  isOnline={isOnline}
                  isDark={isDark}
                  transparentOverMap={true}
                  activeTimerFormatted={
                    transferTimerStatus.isActive
                      ? transferTimerStatus.remainingFormatted
                      : null
                  }
                  onClickTimer={() => {
                    setWalletSubTab('FARES');
                    setActiveTab('WALLET');
                  }}
                />
              </div>
            ) : (
              <AndroidStatusBar
                isOnline={isOnline}
                isDark={isDark}
                transparentOverMap={false}
                activeTimerFormatted={
                  transferTimerStatus.isActive
                    ? transferTimerStatus.remainingFormatted
                    : null
                }
                onClickTimer={() => {
                  setWalletSubTab('FARES');
                  setActiveTab('WALLET');
                }}
              />
            )}

            {/* Cabecera Compacta Obsidian Glass fija (shrink-0) en vistas de contenido */}
            {activeTab !== 'MAPA' && (
              <header
                className={`shrink-0 px-3.5 py-2 border-b flex items-center justify-between gap-2 z-30 ${
                  isDark
                    ? 'bg-[#07090E]/95 border-white/8'
                    : 'bg-[#F4F6FA]/95 border-slate-200/80'
                }`}
              >
                <div className="flex items-center gap-2 min-w-0">
                  <div className="flex items-center -space-x-1.5 shrink-0">
                    <img
                      src={BRAND_TOKENS.metroLogoPath}
                      alt="Logo Metro de Santo Domingo"
                      className="w-7 h-7 rounded-full object-cover border-[1.5px] border-[#0055A5] bg-white shadow-xs"
                    />
                    <img
                      src={BRAND_TOKENS.telefericoLogoPath}
                      alt="Logo Teleférico de Santo Domingo"
                      className="w-7 h-7 rounded-full object-cover border-[1.5px] border-[#DC2626] bg-white shadow-xs"
                    />
                  </div>
                  <div className="min-w-0">
                    <h1 className="text-[13px] font-extrabold tracking-tight text-slate-900 dark:text-white truncate">
                      Metro y Teleférico SD
                    </h1>
                    <p className="text-[10px] text-slate-500 dark:text-slate-400 truncate font-mono-tabular">
                      Metro RD$20 · SIT RD$35 · NORTIC
                    </p>
                  </div>
                </div>

                <div className="flex items-center gap-1.5 shrink-0">
                  <button
                    type="button"
                    onClick={() => setIsDossierOpen(true)}
                    data-testid="open-dossier-btn"
                    aria-label="Abrir Dossier y Validar 5 Estaciones"
                    title="Dossier Técnico OPRET/FITRAM (5 Estaciones)"
                    className="w-8 h-8 rounded-full bg-amber-500/15 border border-amber-400/35 text-amber-600 dark:text-amber-300 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
                  >
                    <FileCheck2 className="w-3.5 h-3.5" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setIsMobileSettingsOpen(true)}
                    data-testid="mobile-settings-btn"
                    aria-label="Ajustes y Accesibilidad"
                    className="w-8 h-8 rounded-full bg-slate-200/80 dark:bg-[#171C28] border border-transparent dark:border-white/8 text-slate-800 dark:text-white flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
                  >
                    <SlidersHorizontal className="w-3.5 h-3.5" />
                  </button>
                </div>
              </header>
            )}

            {/* Toast Feedback Flotante (contenido dentro de la pantalla del teléfono) */}
            {toastBanner && (
              <div className="absolute top-12 left-3 right-3 z-[600] px-3.5 py-2.5 rounded-2xl m3-glass bg-[#10141E]/95 border border-sky-400/40 text-white text-xs font-semibold shadow-2xl flex items-center gap-2 m3-tab-enter">
                <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
                <span className="leading-snug">{toastBanner}</span>
              </div>
            )}

            {/* Área Principal: Mapa Edge-to-Edge 100% o Vistas Scrollables con padding-bottom 114px */}
            {activeTab === 'MAPA' ? (
              <main className="flex-1 relative min-h-0 w-full h-full">
                <DualTransitMap
                  dataset={dataset}
                  selectedLineFilter={selectedLineFilter}
                  onChangeLineFilter={setSelectedLineFilter}
                  selectedStation={selectedStation}
                  onSelectStation={(st) => {
                    setSelectedStationId(st.id);
                    setIsStationSheetOpen(true);
                  }}
                  isSheetOpen={isStationSheetOpen}
                  onSetSheetOpen={setIsStationSheetOpen}
                  activeRoute={routeOnMap}
                  onClearRoute={() => setRouteOnMap(null)}
                  serviceData={serviceData}
                  largeText={largeClear || fontScale >= 115}
                  userLocation={userLocation}
                  nearestStationInfo={nearestStationInfo}
                  onRequestUserLocation={handleRequestUserLocation}
                  onAskAiAboutStation={(station) => {
                    setActiveTab('ASISTENTE');
                    handleSendAiMessage(
                      `Dame información oficial sobre la estación ${station.officialName} (${station.lineId}), conexiones, accesibilidad y tarifa.`,
                      'fast'
                    );
                  }}
                  onOpenQuickNfc={() => setIsNfcModalOpen(true)}
                  onOpenValidationModal={(station) => {
                    setValidationStationModal(station);
                    setValidationNotes('');
                    setValidationStatus('CONFIRMED');
                  }}
                  onOpenDossier={() => setIsDossierOpen(true)}
                  onOpenSettings={() => setIsMobileSettingsOpen(true)}
                  communityReports={communityReports}
                  onReportStationCondition={handleReportStationCondition}
                  onNotifyToast={showToast}
                  isDark={isDark}
                  lang={lang}
                  mapProvider={mapProvider}
                  onChangeMapProvider={setMapProvider}
                />
              </main>
            ) : (
              <main className="flex-1 min-h-0 overflow-y-auto overscroll-contain px-3 pt-3 pb-[114px]">
                {activeTab === 'RUTA' && (
                  <RoutePlannerTab
                    dataset={dataset}
                    originId={originId}
                    destinationId={destinationId}
                    requireStepFree={requireStepFree}
                    includeBusCorridor={includeBusCorridor}
                    onChangeOrigin={setOriginId}
                    onChangeDestination={setDestinationId}
                    onToggleStepFree={setRequireStepFree}
                    onToggleBusCorridor={setIncludeBusCorridor}
                    onViewRouteOnMap={(route) => {
                      setActiveRoute(route);
                      setRouteOnMap(route);
                      setSelectedStationId(route.origin.id);
                      setIsStationSheetOpen(false);
                      setActiveTab('MAPA');
                    }}
                    onStart90MinTimer={() => {
                      setTimerStartedAtMs(Date.now());
                      setWalletSubTab('FARES');
                      setActiveTab('WALLET');
                      showToast(
                        lang === 'es'
                          ? 'Temporizador de 90 minutos (tope integrado RD$35) iniciado.'
                          : '90-minute transfer window timer (RD$35 integrated cap) started.'
                      );
                    }}
                    onAskAiAboutRoute={(route) => {
                      setActiveTab('ASISTENTE');
                      handleSendAiMessage(
                        `Explícame paso a paso cómo hacer la ruta desde ${route.origin.officialName} hasta ${route.destination.officialName} y por qué aplica la tarifa de RD$${route.fareDOP}.`,
                        'fast'
                      );
                    }}
                    savedRoutes={savedRoutes}
                    onSaveCurrentRoute={handleSaveRoute}
                    onDeleteSavedRoute={handleDeleteSavedRoute}
                    frequentShortcuts={frequentShortcuts}
                    onUpdateFrequentShortcut={handleUpdateFrequentShortcut}
                    lang={lang}
                    onUseNearestAsOrigin={handleUseNearestAsOrigin}
                    isLocating={isLocating}
                    walletBalanceDOP={selectedWalletCard ? selectedWalletCard.balanceDOP : null}
                    walletCardTitle={selectedWalletCard?.title}
                    serviceData={serviceData}
                    largeClear={largeClear}
                  />
                )}

                {activeTab === 'WALLET' && (
                  <WalletHubTab
                    key={walletSubTab}
                    dataset={dataset}
                    cards={walletCards}
                    selectedCardId={selectedCardId}
                    onSelectCard={setSelectedCardId}
                    activity={walletActivity}
                    onOpenNfcModal={() => setIsNfcModalOpen(true)}
                    onTopUpCard={handleWalletTopUp}
                    onAddCard={handleAddLinkedCard}
                    timerStartedAtMs={timerStartedAtMs}
                    onStartTimer={() => {
                      setTimerStartedAtMs(Date.now());
                      showToast(
                        lang === 'es'
                          ? 'Ventana de 90 minutos iniciada (RD$35.00).'
                          : '90-minute transfer window started (RD$35.00).'
                      );
                    }}
                    onResetTimer={() => setTimerStartedAtMs(null)}
                    onSpeakText={handleSpeakText}
                    isSpeakingTts={isSpeakingTts}
                    initialSubTab={walletSubTab}
                    lang={lang}
                    verifiedStaleAfterDays={serviceData?.staleAfterDays}
                  />
                )}

                {activeTab === 'ESTACIONES' && (
                  <StationsDirectoryTab
                    dataset={dataset}
                    selectedLineFilter={selectedLineFilter}
                    onChangeLineFilter={setSelectedLineFilter}
                    onSelectStationForMap={(st) => {
                      setSelectedStationId(st.id);
                      setIsStationSheetOpen(true);
                      setActiveTab('MAPA');
                    }}
                    onAskAiAboutStation={(st) => {
                      setActiveTab('ASISTENTE');
                      handleSendAiMessage(
                        `Dame información oficial sobre la estación ${st.officialName} (${st.lineId}), conexiones de transbordo, accesibilidad y tarifa.`,
                        'fast'
                      );
                    }}
                    communityReports={communityReports}
                    lang={lang}
                  />
                )}

                {activeTab === 'ASISTENTE' && (
                  <AiAssistantTab
                    dataset={dataset}
                    messages={chatMessages}
                    onSendMessage={handleSendAiMessage}
                    isSending={isSendingAi}
                    onViewRouteOnMap={(route) => {
                      setOriginId(route.origin.id);
                      setDestinationId(route.destination.id);
                      setActiveRoute(route);
                      setRouteOnMap(route);
                      setSelectedStationId(route.origin.id);
                      setIsStationSheetOpen(false);
                      setActiveTab('MAPA');
                    }}
                    onSpeakText={handleSpeakText}
                    isSpeakingTts={isSpeakingTts}
                    lang={lang}
                  />
                )}
              </main>
            )}

            {/* FLOATING PILL GLASS DOCK (Suspendido 16px sobre el Gesture Pill, exacto 5 ítems) */}
            <nav
              aria-label="Navegación principal Floating Glass Dock"
              data-testid="floating-pill-dock"
              className="absolute left-3 right-3 bottom-[22px] z-[480] m3-floating-dock px-2 py-1.5"
            >
              <div className="grid grid-cols-5 items-center">
                {navItems.map((item) => {
                  const Icon = item.icon;
                  const active = activeTab === item.id;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      data-testid={item.testId}
                      onClick={() => {
                        if (item.id === 'WALLET' && activeTab !== 'WALLET') {
                          setWalletSubTab('CARDS');
                        }
                        setActiveTab(item.id);
                      }}
                      className="relative flex flex-col items-center justify-center py-1 gap-0.5 m3-motion active:scale-95 cursor-pointer group"
                    >
                      {/* Línea luminosa superior indicadora del tab activo */}
                      {active && (
                        <span
                          aria-hidden="true"
                          className="absolute -top-1.5 w-6 h-[3px] rounded-full bg-gradient-to-r from-[#38BDF8] to-[#34D399] shadow-[0_0_10px_rgba(56,189,248,0.9)]"
                        />
                      )}

                      <span
                        className={`w-10 h-7 rounded-full flex items-center justify-center m3-motion ${
                          active
                            ? item.id === 'ASISTENTE'
                              ? 'bg-gradient-to-r from-[#0055A5] to-[#16A34A] text-white shadow-sm'
                              : item.id === 'WALLET'
                              ? 'bg-gradient-to-r from-[#0055A5] to-[#0D9488] text-white shadow-sm'
                              : 'bg-[#0055A5] text-white shadow-sm'
                            : 'bg-transparent text-slate-600 dark:text-slate-400 group-hover:bg-slate-200/50 dark:group-hover:bg-white/10'
                        }`}
                      >
                        <Icon className="w-4 h-4" />
                      </span>
                      <span
                        className={`text-[10px] leading-tight tracking-tight ${
                          active
                            ? 'font-extrabold text-[#0055A5] dark:text-sky-300'
                            : 'font-semibold text-slate-600 dark:text-slate-400'
                        }`}
                      >
                        {lang === 'es' ? item.labelEs : item.labelEn}
                      </span>

                      {item.id === 'WALLET' && transferTimerStatus.isActive && (
                        <span
                          className="absolute top-0.5 right-3 w-2 h-2 rounded-full bg-amber-400 animate-ping"
                          title="Ventana SIT 90m activa"
                        />
                      )}
                    </button>
                  );
                })}
              </div>
            </nav>

            {/* Barra de Gestos Android Puro fija en el borde inferior */}
            <div className="pointer-events-none absolute bottom-0 inset-x-0 z-[475]">
              <AndroidGestureBar isDark={isDark} />
            </div>

            {/* Modal Full-Blur Simulador de Pago NFC Google Wallet */}
            <NfcTapModal
              isOpen={isNfcModalOpen}
              onClose={() => setIsNfcModalOpen(false)}
              card={selectedWalletCard}
              stationName={selectedStation?.officialName || 'Juan Pablo Duarte'}
              onSimulateTap={handleSimulateNfcTap}
              lang={lang}
            />

            {/* Hoja Inferior de Ajustes Material 3 (Accesibilidad Ley 5-13, Tema, Idioma, Privacidad Ley 172-13, Nube) */}
            {isMobileSettingsOpen && (
              <div
                className="absolute inset-0 z-[950] bg-black/65 backdrop-blur-xs flex items-end justify-center"
                onClick={() => setIsMobileSettingsOpen(false)}
              >
                <div
                  className="w-full rounded-t-[28px] bg-white dark:bg-[#1A1D24] border-t border-slate-200 dark:border-white/10 p-5 pb-7 shadow-2xl m3-sheet-enter"
                  onClick={(e) => e.stopPropagation()}
                >
                  <div className="w-10 h-1 rounded-full bg-slate-300 dark:bg-white/25 mx-auto mb-4" />
                  <div className="flex items-center justify-between mb-4">
                    <div>
                      <h3 className="text-base font-extrabold text-slate-900 dark:text-white">
                        {lang === 'es' ? 'Ajustes y Accesibilidad' : 'Settings & Accessibility'}
                      </h3>
                      <p className="text-[11px] text-slate-500 dark:text-slate-400">
                        {lang === 'es'
                          ? 'Ley 5-13 · Ley 172-13 · Demo NORTIC'
                          : 'Law 5-13 · Law 172-13 · NORTIC Demo'}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => setIsMobileSettingsOpen(false)}
                      aria-label={lang === 'es' ? 'Cerrar ajustes' : 'Close settings'}
                      className="min-h-[38px] min-w-[38px] rounded-2xl bg-slate-100 dark:bg-[#242832] text-slate-700 dark:text-slate-200 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
                    >
                      <X className="w-4 h-4" />
                    </button>
                  </div>

                  <button
                    type="button"
                    role="switch"
                    aria-checked={largeClear}
                    data-testid="switch-large-clear"
                    onClick={() => setLargeClear((prev) => !prev)}
                    className="w-full mb-3 p-3 rounded-2xl border border-slate-200/80 dark:border-white/10 bg-slate-50 dark:bg-[#242832] flex items-center justify-between gap-3 text-left cursor-pointer m3-motion"
                  >
                    <span className="flex items-center gap-2.5 min-w-0">
                      <ZoomIn className="w-5 h-5 text-emerald-500 shrink-0" />
                      <span className="min-w-0">
                        <span className="block text-sm font-extrabold text-slate-900 dark:text-white">
                          {lang === 'es' ? 'Más grande y claro' : 'Larger and clearer'}
                        </span>
                        <span className="block text-[11px] text-slate-600 dark:text-slate-400 leading-snug">
                          {lang === 'es'
                            ? 'Texto al 130 % y, en Ruta, lo esencial primero'
                            : 'Text at 130% and, in Route, the essentials first'}
                        </span>
                      </span>
                    </span>
                    <span
                      className={`relative inline-flex h-7 w-12 shrink-0 items-center rounded-full border transition-colors ${
                        largeClear
                          ? 'bg-emerald-600 border-emerald-400/60'
                          : 'bg-slate-300 dark:bg-[#0B0E15] border-slate-300 dark:border-white/15'
                      }`}
                    >
                      <span
                        className={`inline-block h-5 w-5 rounded-full bg-white shadow-sm transition-transform ${
                          largeClear ? 'translate-x-6' : 'translate-x-1'
                        }`}
                      />
                    </span>
                  </button>

                  <div className="grid grid-cols-2 gap-2.5 mb-3">
                    <button
                      type="button"
                      onClick={() => setIsDark((prev) => !prev)}
                      className="min-h-[46px] px-3 py-2.5 rounded-2xl border border-slate-200/80 dark:border-white/10 bg-slate-50 dark:bg-[#242832] text-slate-900 dark:text-white text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                    >
                      {isDark ? (
                        <Sun className="w-4 h-4 text-amber-400" />
                      ) : (
                        <Moon className="w-4 h-4 text-sky-600" />
                      )}
                      {isDark
                        ? lang === 'es'
                          ? 'Modo Claro'
                          : 'Light Mode'
                        : lang === 'es'
                        ? 'Modo Oscuro'
                        : 'Dark Mode'}
                    </button>

                    <button
                      type="button"
                      onClick={() => setLang((prev) => (prev === 'es' ? 'en' : 'es'))}
                      className="min-h-[46px] px-3 py-2.5 rounded-2xl border border-slate-200/80 dark:border-white/10 bg-slate-50 dark:bg-[#242832] text-slate-900 dark:text-white text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                    >
                      <Globe className="w-4 h-4 text-sky-500" />
                      {lang === 'es' ? 'Idioma: ES' : 'Language: EN'}
                    </button>

                    <button
                      type="button"
                      onClick={cycleFontScale}
                      className="min-h-[46px] px-3 py-2.5 rounded-2xl border border-slate-200/80 dark:border-white/10 bg-slate-50 dark:bg-[#242832] text-slate-900 dark:text-white text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                    >
                      <Type className="w-4 h-4 text-emerald-500" />
                      {lang === 'es'
                        ? `Texto: ${largeClear ? Math.max(fontScale, 130) : fontScale}%`
                        : `Text: ${largeClear ? Math.max(fontScale, 130) : fontScale}%`}
                    </button>

                    {currentUser ? (
                      <button
                        type="button"
                        onClick={() => {
                          handleGoogleSignOut();
                          setIsMobileSettingsOpen(false);
                        }}
                        className="min-h-[46px] px-3 py-2.5 rounded-2xl border border-emerald-500/40 bg-emerald-500/10 text-emerald-700 dark:text-emerald-300 text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                      >
                        <LogOut className="w-4 h-4" />
                        {lang === 'es' ? 'Cerrar Nube' : 'Sign Out'}
                      </button>
                    ) : (
                      <button
                        type="button"
                        onClick={() => {
                          handleGoogleSignIn();
                          setIsMobileSettingsOpen(false);
                        }}
                        className="min-h-[46px] px-3 py-2.5 rounded-2xl border border-slate-200/80 dark:border-white/10 bg-slate-50 dark:bg-[#242832] text-slate-900 dark:text-white text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                      >
                        <LogIn className="w-4 h-4 text-sky-500" />
                        {lang === 'es' ? 'Sync Nube' : 'Cloud Sync'}
                      </button>
                    )}
                  </div>

                  {isInstallable && (
                    <button
                      type="button"
                      onClick={() => {
                        install();
                        setIsMobileSettingsOpen(false);
                      }}
                      className="w-full min-h-[44px] mb-2 px-4 rounded-2xl bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                    >
                      <Download className="w-4 h-4" />
                      {lang === 'es' ? 'Instalar App PWA' : 'Install PWA App'}
                    </button>
                  )}

                  <div className="grid grid-cols-1 gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        setIsMobileSettingsOpen(false);
                        setIsDossierOpen(true);
                      }}
                      className="w-full min-h-[44px] px-4 rounded-2xl bg-amber-500/15 border border-amber-500/35 text-amber-800 dark:text-amber-300 text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                    >
                      <FileCheck2 className="w-4 h-4" />
                      {lang === 'es'
                        ? 'Dossier Técnico & Validar 5 Estaciones'
                        : 'Technical Dossier & Validate 5 Stations'}
                    </button>

                    <button
                      type="button"
                      onClick={() => {
                        setIsMobileSettingsOpen(false);
                        setIsPrivacyModalOpen(true);
                      }}
                      className="w-full min-h-[42px] px-4 rounded-2xl bg-slate-100 dark:bg-[#242832] text-slate-700 dark:text-slate-200 text-xs font-bold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                    >
                      <ShieldCheck className="w-4 h-4 text-emerald-500" />
                      {lang === 'es'
                        ? 'Privacidad Ley 172-13 y Aviso NORTIC'
                        : 'Privacy Law 172-13 & NORTIC Notice'}
                    </button>
                  </div>
                </div>
              </div>
            )}

            {/* Institutional Dossier & Geodesic Validation Report Modal */}
            <InstitutionalDossierModal
              isOpen={isDossierOpen}
              onClose={() => setIsDossierOpen(false)}
              dataset={dataset}
              onConfirmStationValidation={handleConfirmStationValidation}
              validationReports={validationReports}
              lang={lang}
            />

            {/* Single Station Geodesic Validation Modal */}
            {validationStationModal && (
              <div className="absolute inset-0 z-[1000] flex items-end justify-center bg-black/75 backdrop-blur-xs">
                <div className="w-full rounded-t-[28px] bg-[#1A1D24] border-t border-white/10 p-5 pb-7 text-slate-100 shadow-2xl m3-sheet-enter">
                  <div className="w-10 h-1 rounded-full bg-white/25 mx-auto mb-3.5" />
                  <div className="flex items-start justify-between gap-3 mb-3">
                    <div>
                      <span className="text-[10px] font-mono-tabular uppercase tracking-wider px-2 py-0.5 rounded-full bg-emerald-500/20 text-emerald-300 border border-emerald-500/30">
                        Auditoría Geodésica OPRET / FITRAM
                      </span>
                      <h3 className="text-base font-extrabold mt-1">
                        {validationStationModal.officialName}
                      </h3>
                    </div>
                    <button
                      type="button"
                      onClick={() => setValidationStationModal(null)}
                      aria-label="Cerrar validación"
                      className="w-8 h-8 rounded-full bg-white/10 hover:bg-white/20 text-slate-200 flex items-center justify-center cursor-pointer"
                    >
                      <X className="w-4 h-4" />
                    </button>
                  </div>

                  <div className="rounded-2xl bg-[#0F1115] border border-white/10 p-3 text-[11px] font-mono-tabular space-y-1 mb-3.5">
                    <div>ID: {validationStationModal.id}</div>
                    <div>
                      GPS: {validationStationModal.coordinates.lat.toFixed(5)},{' '}
                      {validationStationModal.coordinates.lng.toFixed(5)}
                    </div>
                    <div>Dist. vía: {validationStationModal.distanceToTrackMeters} m</div>
                    <div className="text-slate-400">
                      Fuente: {validationStationModal.coordinateSource}
                    </div>
                  </div>

                  <label className="block text-xs font-bold text-slate-300 mb-1.5">
                    Resultado de inspección técnica:
                  </label>
                  <div className="grid grid-cols-3 gap-1.5 mb-3">
                    {(
                      [
                        { id: 'CONFIRMED', label: 'Confirmada' },
                        { id: 'NEEDS_CORRECTION', label: 'Ajustar GPS' },
                        { id: 'ACCESSIBILITY_ISSUE', label: 'Falla Ascensor' },
                      ] as const
                    ).map((opt) => (
                      <button
                        key={opt.id}
                        type="button"
                        onClick={() => setValidationStatus(opt.id)}
                        className={`py-2 px-2 rounded-xl text-[11px] font-bold border m3-motion cursor-pointer ${
                          validationStatus === opt.id
                            ? 'bg-[#0055A5] border-sky-400 text-white'
                            : 'bg-[#242832] border-white/10 text-slate-300'
                        }`}
                      >
                        {opt.label}
                      </button>
                    ))}
                  </div>

                  <label className="block text-xs font-bold text-slate-300 mb-1">
                    Observaciones de campo:
                  </label>
                  <textarea
                    rows={2}
                    value={validationNotes}
                    onChange={(e) => setValidationNotes(e.target.value)}
                    placeholder="Ej. Coordenadas verificadas frente al acceso norte..."
                    className="w-full rounded-2xl bg-[#0F1115] border border-white/10 p-2.5 text-xs text-slate-100 mb-4 focus:outline-none focus:border-sky-500"
                  />

                  <div className="flex items-center justify-end gap-2">
                    <button
                      type="button"
                      onClick={() => setValidationStationModal(null)}
                      className="px-3.5 py-2.5 rounded-2xl bg-[#242832] text-xs font-bold text-slate-300 cursor-pointer"
                    >
                      Cancelar
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        handleConfirmStationValidation(
                          validationStationModal,
                          validationStatus,
                          validationNotes || 'Coordenadas confirmadas en inspección.'
                        );
                        setValidationStationModal(null);
                      }}
                      className="px-4 py-2.5 rounded-2xl bg-emerald-600 hover:bg-emerald-500 text-xs font-bold text-white shadow-md active:scale-95 m3-motion cursor-pointer"
                    >
                      Guardar Validación
                    </button>
                  </div>
                </div>
              </div>
            )}

            {/* Law 172-13 Privacy & NORTIC Institutional Notice Modal */}
            {isPrivacyModalOpen && (
              <div className="absolute inset-0 z-[1000] flex items-end justify-center bg-black/75 backdrop-blur-xs">
                <div className="w-full rounded-t-[28px] bg-[#1A1D24] border-t border-white/10 p-5 pb-7 text-slate-100 shadow-2xl m3-sheet-enter">
                  <div className="w-10 h-1 rounded-full bg-white/25 mx-auto mb-3.5" />
                  <div className="flex items-start justify-between gap-3 mb-3.5">
                    <div className="flex items-center gap-2">
                      <ShieldCheck className="w-5 h-5 text-emerald-400 shrink-0" />
                      <h3 className="text-sm font-extrabold">
                        Privacidad (Ley 172-13) y Aviso NORTIC
                      </h3>
                    </div>
                    <button
                      type="button"
                      onClick={() => setIsPrivacyModalOpen(false)}
                      aria-label="Cerrar privacidad"
                      className="w-8 h-8 rounded-full bg-white/10 hover:bg-white/20 text-slate-200 flex items-center justify-center cursor-pointer"
                    >
                      <X className="w-4 h-4" />
                    </button>
                  </div>

                  <div className="space-y-2.5 text-xs text-slate-300 leading-relaxed">
                    <p>
                      <strong className="text-white">1. Sin Cuenta Obligatoria:</strong> El
                      planificador, tarifa oficial (RD$20 / SIT RD$35 en 90m), mapa dual y asistente IA son
                      100% gratuitos y no exigen registro.
                    </p>
                    <p>
                      <strong className="text-white">2. GPS Bajo Demanda:</strong> Tu
                      ubicación solo se consulta al tocar el botón GPS y no se almacena en
                      servidores externos.
                    </p>
                    <p>
                      <strong className="text-white">3. Aviso NORTIC:</strong>{' '}
                      {BRAND_TOKENS.disclaimerEs}
                    </p>
                    <div className="p-3 rounded-2xl bg-amber-500/10 border border-amber-500/30 text-amber-200 text-[11px]">
                      {BRAND_TOKENS.requestOfficialAssetsNoticeEs}
                    </div>
                  </div>

                  <div className="mt-4">
                    <button
                      type="button"
                      onClick={() => setIsPrivacyModalOpen(false)}
                      className="w-full min-h-[44px] rounded-2xl bg-[#0055A5] hover:bg-[#004488] text-white font-bold text-xs active:scale-95 m3-motion cursor-pointer"
                    >
                      Entendido
                    </button>
                  </div>
                </div>
              </div>
            )}
          </div>
        </div>
      </div>
    </AppErrorBoundary>
  );
}
