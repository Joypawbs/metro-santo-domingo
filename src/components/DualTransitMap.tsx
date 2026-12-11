/**
 * @file DualTransitMap.tsx
 * @description Mapa Edge-to-Edge Material Design 3 (Android Puro) para el Metro y Teleférico
 * de Santo Domingo con las 47 estaciones reales:
 * - Lienzo cartográfico 100% Edge-to-Edge (Leaflet OSM + Google Maps Platform dual).
 * - Barra de búsqueda flotante con Glassmorphism (`blur(20px) saturate(160%)`), logos oficiales y autocompletado.
 * - Chips flotantes de líneas oficiales (L1, L2, L2C, T1, T2) y conmutador instantáneo Google/OSM.
 * - FAB estilo Squircle (16px) para GPS "Estación más cercana" + acceso rápido IA.
 * - Bottom Sheet deslizable Material 3 con tirador superior, vista integrada de Google Maps con bordes
 *   redondeados y botón principal "Iniciar navegación".
 * - Recálculo automático `map.invalidateSize()` al montar, redimensionar o cambiar vista.
 */

import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  APIProvider,
  AdvancedMarker,
  Map as GoogleMap,
  useMap,
} from '@vis.gl/react-google-maps';
import {
  Accessibility,
  AlertTriangle,
  Building2,
  CheckCircle2,
  Compass,
  ExternalLink,
  FileCheck2,
  Footprints,
  Layers,
  MapPin,
  MessageCircle,
  Navigation,
  Nfc,
  Search,
  SlidersHorizontal,
  Sparkles,
  Users,
  X,
  CreditCard,
} from 'lucide-react';
import { BRAND_TOKENS } from '../config/brandTokens';
import {
  OfficialTransitNetworkDataset,
  TransitLineId,
  TransitStation,
} from '../data/officialTransitData';
import { ComputedTransitRoute } from '../utils/transitEngine';
import {
  buildRouteMapStrokes,
  PIN_ROLE_COLORS,
  PinRole,
  pinRoleFor,
  pinRoleLabel,
  RouteMapStroke,
} from '../utils/routeItinerary';
import { acceptsContactless, ServiceData } from '../data/serviceData';
import { pendingNoteLine } from '../utils/pendingNote';
import { ServiceBanner } from './ServiceBanner';
import { RouteItineraryPanel } from './RouteItineraryPanel';
import {
  buildWhatsAppArrivalMessage,
  CrowdLevel,
  estimateStationCrowdLevel,
  getStationUrbanContext,
  StationCommunityReport,
} from '../utils/commuterUtils';

declare global {
  // eslint-disable-next-line no-var
  var google: any;
}

export type MapProviderMode = 'GOOGLE_MAPS' | 'OSM_FALLBACK';

interface DualTransitMapProps {
  dataset: OfficialTransitNetworkDataset;
  selectedLineFilter: TransitLineId | 'ALL';
  onChangeLineFilter: (line: TransitLineId | 'ALL') => void;
  selectedStation: TransitStation | null;
  onSelectStation: (station: TransitStation) => void;
  isSheetOpen: boolean;
  onSetSheetOpen: (open: boolean) => void;
  /** Ruta que el usuario pidió ver en el mapa (null = solo la red) */
  activeRoute: ComputedTransitRoute | null;
  onClearRoute: () => void;
  serviceData: ServiceData | null;
  largeText: boolean;
  userLocation: { lat: number; lng: number } | null;
  nearestStationInfo: {
    station: TransitStation;
    distanceMeters: number;
    walkingMinutes: number;
  } | null;
  onRequestUserLocation: () => void;
  onAskAiAboutStation: (station: TransitStation) => void;
  onOpenQuickNfc: () => void;
  onOpenValidationModal: (station: TransitStation) => void;
  onOpenDossier: () => void;
  onOpenSettings: () => void;
  communityReports: Record<string, StationCommunityReport>;
  onReportStationCondition: (
    stationId: string,
    update: { crowdOverride?: CrowdLevel; elevatorIssue?: boolean }
  ) => void;
  onNotifyToast: (msg: string) => void;
  isDark: boolean;
  lang: 'es' | 'en';
  mapProvider: MapProviderMode;
  onChangeMapProvider: (provider: MapProviderMode) => void;
}

const SANTO_DOMINGO_CENTER = { lat: 18.4861, lng: -69.9312 };

const BUS_STROKE = '#D97706';
const WALK_STROKE = '#64748B';

const foldText = (s: string) =>
  s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');

/** Estilo de cada tramo: tren o góndola con el color de su línea; bus y caminata punteados */
function strokeStyle(stroke: RouteMapStroke, lineColors: Record<string, string>) {
  if (stroke.kind === 'bus') return { color: BUS_STROKE, weight: 5, dash: '10, 9' };
  if (stroke.kind === 'transfer') return { color: WALK_STROKE, weight: 4, dash: '2, 7' };
  return { color: lineColors[stroke.lineId] || '#0055A5', weight: 7, dash: undefined };
}

function roleTagHtml(role: PinRole, lang: 'es' | 'en'): string {
  return `<span style="position:absolute;top:100%;left:50%;transform:translate(-50%,3px);white-space:nowrap;padding:1px 6px;border-radius:9999px;background:${PIN_ROLE_COLORS[role]};color:#fff;font:700 10px/1.4 system-ui,sans-serif;box-shadow:0 1px 4px rgba(0,0,0,.45)">${pinRoleLabel(role, lang)}</span>`;
}

const GoogleMapsTransitOverlay: React.FC<{
  dataset: OfficialTransitNetworkDataset;
  selectedLineFilter: TransitLineId | 'ALL';
  activeRoute: ComputedTransitRoute | null;
  userLocation: { lat: number; lng: number } | null;
  walkingTargetStation: TransitStation | null;
}> = ({
  dataset,
  selectedLineFilter,
  activeRoute,
  userLocation,
  walkingTargetStation,
}) => {
  const map = useMap();

  useEffect(() => {
    if (!map || typeof google === 'undefined' || !google.maps) return;
    const polylines: any[] = [];

    for (const line of dataset.lines) {
      if (selectedLineFilter !== 'ALL' && line.id !== selectedLineFilter) {
        continue;
      }
      const lineStations = dataset.stations
        .filter((s) => s.lineId === line.id)
        .sort((a, b) => a.order - b.order);

      if (lineStations.length < 2) continue;

      const poly = new google.maps.Polyline({
        path: lineStations.map((s) => ({
          lat: s.coordinates.lat,
          lng: s.coordinates.lng,
        })),
        geodesic: true,
        strokeColor: line.colorHex,
        strokeOpacity: activeRoute ? 0.4 : 0.9,
        strokeWeight: line.mode === 'TELEFERICO' ? 4 : 5,
        map,
      });
      polylines.push(poly);
    }

    if (activeRoute) {
      const lineColors: Record<string, string> = {};
      for (const l of dataset.lines) lineColors[l.id] = l.colorHex;
      for (const stroke of buildRouteMapStrokes(activeRoute)) {
        const st = strokeStyle(stroke, lineColors);
        const dashed = stroke.kind !== 'ride';
        polylines.push(
          new google.maps.Polyline({
            path: stroke.points,
            geodesic: true,
            strokeColor: st.color,
            strokeOpacity: dashed ? 0 : 0.98,
            strokeWeight: st.weight,
            icons: dashed
              ? [
                  {
                    icon: {
                      path: stroke.kind === 'bus' ? 'M 0,-1 0,1' : google.maps.SymbolPath.CIRCLE,
                      strokeOpacity: 1,
                      scale: stroke.kind === 'bus' ? 3 : 2,
                    },
                    offset: '0',
                    repeat: stroke.kind === 'bus' ? '14px' : '9px',
                  },
                ]
              : undefined,
            zIndex: 50,
            map,
          })
        );
      }
    }

    if (userLocation && walkingTargetStation) {
      const walkPoly = new google.maps.Polyline({
        path: [
          userLocation,
          {
            lat: walkingTargetStation.coordinates.lat,
            lng: walkingTargetStation.coordinates.lng,
          },
        ],
        geodesic: true,
        strokeColor: '#38BDF8',
        strokeOpacity: 0.95,
        strokeWeight: 4,
        zIndex: 60,
        map,
      });
      polylines.push(walkPoly);
    }

    return () => {
      polylines.forEach((p) => p.setMap(null));
    };
  }, [map, dataset, selectedLineFilter, activeRoute, userLocation, walkingTargetStation]);

  return null;
};

export const DualTransitMap: React.FC<DualTransitMapProps> = ({
  dataset,
  selectedLineFilter,
  onChangeLineFilter,
  selectedStation,
  onSelectStation,
  isSheetOpen,
  onSetSheetOpen,
  activeRoute,
  onClearRoute,
  serviceData,
  largeText,
  userLocation,
  nearestStationInfo,
  onRequestUserLocation,
  onAskAiAboutStation,
  onOpenQuickNfc,
  onOpenValidationModal,
  onOpenDossier,
  onOpenSettings,
  communityReports,
  onReportStationCondition,
  onNotifyToast,
  isDark,
  lang,
  mapProvider,
  onChangeMapProvider,
}) => {
  const googleMapsApiKey =
    (import.meta as any).env?.VITE_GOOGLE_MAPS_API_KEY || '';
  const hasConfiguredGoogleKey =
    Boolean(googleMapsApiKey) &&
    googleMapsApiKey !== 'YOUR_API_KEY' &&
    googleMapsApiKey !== 'MY_GOOGLE_MAPS_API_KEY';

  const leafletContainerRef = useRef<HTMLDivElement | null>(null);
  const leafletMapRef = useRef<any>(null);
  const leafletLayerGroupRef = useRef<any>(null);
  const fittedRouteKeyRef = useRef<string | null>(null);

  const [searchQuery, setSearchQuery] = useState('');
  const [isSearchFocused, setIsSearchFocused] = useState(false);
  const [showGoogleEmbed, setShowGoogleEmbed] = useState(true);
  const [walkingTargetStation, setWalkingTargetStation] =
    useState<TransitStation | null>(null);
  const [walkingRouteSummary, setWalkingRouteSummary] = useState<string | null>(
    null
  );

  // Mantener la vista integrada de Google Maps visible al cambiar estación
  useEffect(() => {
    setShowGoogleEmbed(true);
  }, [selectedStation?.id]);

  const filteredStations = useMemo(() => {
    if (selectedLineFilter === 'ALL') return dataset.stations;
    return dataset.stations.filter((s) => s.lineId === selectedLineFilter);
  }, [dataset.stations, selectedLineFilter]);

  const searchResults = useMemo(() => {
    const q = foldText(searchQuery.trim());
    if (!q) return [];
    return dataset.stations
      .filter(
        (s) =>
          foldText(s.officialName).includes(q) ||
          foldText(s.sector).includes(q) ||
          s.lineId.toLowerCase().includes(q)
      )
      .slice(0, 6);
  }, [dataset.stations, searchQuery]);

  const lineColorLookup = useMemo(() => {
    const map: Record<string, string> = {};
    for (const l of dataset.lines) {
      map[l.id] = l.colorHex;
    }
    return map;
  }, [dataset.lines]);

  // Inicializar y actualizar capa Leaflet estrictamente centrada en el Gran Santo Domingo (zoom 12, minZoom 11)
  useEffect(() => {
    const effectiveProvider: MapProviderMode =
      mapProvider === 'GOOGLE_MAPS' && hasConfiguredGoogleKey
        ? 'GOOGLE_MAPS'
        : 'OSM_FALLBACK';

    if (effectiveProvider !== 'OSM_FALLBACK') return;
    const L = (window as any).L;
    if (!L || !leafletContainerRef.current) return;

    if (!leafletMapRef.current) {
      const mapInstance = L.map(leafletContainerRef.current, {
        center: [SANTO_DOMINGO_CENTER.lat, SANTO_DOMINGO_CENTER.lng],
        zoom: 12,
        minZoom: 11,
        maxZoom: 18,
        zoomControl: false,
        attributionControl: false,
      });

      mapInstance.setView([SANTO_DOMINGO_CENTER.lat, SANTO_DOMINGO_CENTER.lng], 12);

      L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
        minZoom: 11,
        maxZoom: 18,
      }).addTo(mapInstance);

      leafletLayerGroupRef.current = L.layerGroup().addTo(mapInstance);
      leafletMapRef.current = mapInstance;

      // Garantizar cero zonas grises y centro exacto en Santo Domingo
      setTimeout(() => {
        mapInstance.invalidateSize();
        if (mapInstance.getZoom() < 12) {
          mapInstance.setView([SANTO_DOMINGO_CENTER.lat, SANTO_DOMINGO_CENTER.lng], 12);
        }
      }, 80);
      setTimeout(() => mapInstance.invalidateSize(), 280);
    }

    const mapInstance = leafletMapRef.current;
    const layerGroup = leafletLayerGroupRef.current;
    layerGroup.clearLayers();
    mapInstance.invalidateSize();

    // 1. Trazado de líneas oficiales
    for (const line of dataset.lines) {
      if (selectedLineFilter !== 'ALL' && line.id !== selectedLineFilter) {
        continue;
      }
      const pts = dataset.stations
        .filter((s) => s.lineId === line.id)
        .sort((a, b) => a.order - b.order)
        .map((s) => [s.coordinates.lat, s.coordinates.lng]);

      if (pts.length < 2) continue;

      L.polyline(pts, {
        color: line.colorHex,
        weight: line.mode === 'TELEFERICO' ? 4 : 5,
        opacity: activeRoute ? 0.42 : 0.92,
        dashArray: line.mode === 'TELEFERICO' ? '7, 6' : undefined,
      }).addTo(layerGroup);
    }

    // 2. Ruta planificada: cada tramo con su estilo (bus y cambio a pie no se dibujan como vía)
    if (activeRoute) {
      for (const stroke of buildRouteMapStrokes(activeRoute)) {
        const st = strokeStyle(stroke, lineColorLookup);
        if (stroke.kind === 'ride') {
          L.polyline(
            stroke.points.map((p) => [p.lat, p.lng]),
            { color: '#FFFFFF', weight: st.weight + 4, opacity: 0.85 }
          ).addTo(layerGroup);
        }
        L.polyline(
          stroke.points.map((p) => [p.lat, p.lng]),
          { color: st.color, weight: st.weight, opacity: 0.98, dashArray: st.dash, lineCap: 'round' }
        ).addTo(layerGroup);
      }
    }

    // 3. Ruta peatonal caminando
    if (userLocation && walkingTargetStation) {
      L.polyline(
        [
          [userLocation.lat, userLocation.lng],
          [
            walkingTargetStation.coordinates.lat,
            walkingTargetStation.coordinates.lng,
          ],
        ],
        {
          color: '#38BDF8',
          weight: 4,
          dashArray: '6, 8',
          opacity: 0.95,
        }
      ).addTo(layerGroup);
    }

    // 4. Marcador GPS del usuario
    if (userLocation) {
      const userIcon = L.divIcon({
        className: 'custom-user-loc',
        html: `<div style="width:18px;height:18px;border-radius:9999px;background:#38BDF8;border:3px solid #ffffff;box-shadow:0 0 14px rgba(56,189,248,0.95);"></div>`,
        iconSize: [18, 18],
        iconAnchor: [9, 9],
      });
      L.marker([userLocation.lat, userLocation.lng], { icon: userIcon })
        .bindTooltip(lang === 'es' ? 'Tu ubicación GPS' : 'Your GPS location')
        .addTo(layerGroup);
    }

    // 5. Marcadores de estaciones oficiales
    for (const st of filteredStations) {
      const color = lineColorLookup[st.lineId] || '#0055A5';
      const isSelected = selectedStation?.id === st.id;
      const isInRoute = activeRoute?.orderedStations.some((r) => r.id === st.id);
      const role = activeRoute ? pinRoleFor(activeRoute, st.id) : null;
      const size = isSelected || role ? 22 : isInRoute ? 18 : 14;
      const border = isSelected
        ? '3px solid #FACC15'
        : '2.5px solid #FFFFFF';

      const stationIcon = L.divIcon({
        className: 'custom-station-pin',
        html: `<div style="position:relative;width:${size}px;height:${size}px;border-radius:9999px;background:${color};border:${role ? `3px solid ${PIN_ROLE_COLORS[role]}` : border};box-shadow:0 2px 8px rgba(0,0,0,0.5);display:flex;align-items:center;justify-content:center;color:#fff;font-size:9px;font-weight:800;">${st.lineId.startsWith('T') ? 'T' : ''}${role ? roleTagHtml(role, lang) : ''}</div>`,
        iconSize: [size, size],
        iconAnchor: [size / 2, size / 2],
      });

      const marker = L.marker([st.coordinates.lat, st.coordinates.lng], {
        icon: stationIcon,
        zIndexOffset: role ? 1000 : 0,
        keyboard: true,
        title: `${st.officialName} (${st.lineId})`,
      });
      marker.on('click', () => {
        onSelectStation(st);
        onSetSheetOpen(true);
      });
      marker.bindTooltip(`${st.officialName} (${st.lineId})`, {
        direction: 'top',
        offset: [0, -8],
      });
      marker.addTo(layerGroup);
    }

    const routeKey = activeRoute
      ? `${activeRoute.origin.id}>${activeRoute.destination.id}:${activeRoute.segments.length}`
      : null;
    if (activeRoute && routeKey !== fittedRouteKeyRef.current) {
      fittedRouteKeyRef.current = routeKey;
      mapInstance.fitBounds(
        activeRoute.orderedStations.map((s) => [s.coordinates.lat, s.coordinates.lng]),
        { paddingTopLeft: [24, 190], paddingBottomRight: [24, 260], maxZoom: 15, animate: true }
      );
    } else if (selectedStation && !activeRoute) {
      fittedRouteKeyRef.current = null;
      const targetZoom = Math.max(12, mapInstance.getZoom() || 12);
      mapInstance.setView(
        [selectedStation.coordinates.lat, selectedStation.coordinates.lng],
        targetZoom,
        { animate: true, duration: 0.4 }
      );
    }
  }, [
    mapProvider,
    hasConfiguredGoogleKey,
    dataset,
    selectedLineFilter,
    filteredStations,
    selectedStation,
    activeRoute,
    userLocation,
    walkingTargetStation,
    lineColorLookup,
    onSelectStation,
    onSetSheetOpen,
    lang,
  ]);

  // Listener global de resize + ResizeObserver para invalidateSize sin lag ni zonas grises
  useEffect(() => {
    const invalidate = () => {
      if (leafletMapRef.current) {
        leafletMapRef.current.invalidateSize();
      }
    };
    window.addEventListener('resize', invalidate);

    let observer: ResizeObserver | null = null;
    if (leafletContainerRef.current && typeof ResizeObserver !== 'undefined') {
      observer = new ResizeObserver(() => invalidate());
      observer.observe(leafletContainerRef.current);
    }

    const effectiveProvider =
      mapProvider === 'GOOGLE_MAPS' && hasConfiguredGoogleKey
        ? 'GOOGLE_MAPS'
        : 'OSM_FALLBACK';
    if (effectiveProvider === 'GOOGLE_MAPS' && leafletMapRef.current) {
      leafletMapRef.current.remove();
      leafletMapRef.current = null;
      leafletLayerGroupRef.current = null;
    }

    return () => {
      window.removeEventListener('resize', invalidate);
      if (observer) observer.disconnect();
    };
  }, [mapProvider, hasConfiguredGoogleKey]);

  // Limpiar instancia Leaflet al desmontar pestaña Mapa
  useEffect(() => {
    return () => {
      if (leafletMapRef.current) {
        leafletMapRef.current.remove();
        leafletMapRef.current = null;
        leafletLayerGroupRef.current = null;
      }
    };
  }, []);

  const handleComputeWalkingRoute = (target: TransitStation) => {
    setWalkingTargetStation(target);
    if (!userLocation) {
      onRequestUserLocation();
      setWalkingRouteSummary(
        lang === 'es'
          ? `Calculando ruta a pie hacia ${target.officialName}...`
          : `Calculating walking route to ${target.officialName}...`
      );
      return;
    }

    const toRad = (v: number) => (v * Math.PI) / 180;
    const dLat = toRad(target.coordinates.lat - userLocation.lat);
    const dLng = toRad(target.coordinates.lng - userLocation.lng);
    const a =
      Math.sin(dLat / 2) ** 2 +
      Math.cos(toRad(userLocation.lat)) *
        Math.cos(toRad(target.coordinates.lat)) *
        Math.sin(dLng / 2) ** 2;
    const meters = Math.round(
      6371000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a))
    );
    const mins = Math.max(1, Math.round(meters / 75));
    setWalkingRouteSummary(
      lang === 'es'
        ? `A pie hacia ${target.officialName}: ${meters} m (~${mins} min)`
        : `Walk to ${target.officialName}: ${meters} m (~${mins} min)`
    );
  };

  const renderGoogleMapsCanvas = () => (
    <APIProvider apiKey={googleMapsApiKey}>
      <GoogleMap
        defaultCenter={SANTO_DOMINGO_CENTER}
        defaultZoom={12}
        minZoom={11}
        mapId="METRO_SD_M3_MAP"
        colorScheme={isDark ? 'DARK' : 'LIGHT'}
        gestureHandling="greedy"
        disableDefaultUI
        className="w-full h-full"
      >
        <GoogleMapsTransitOverlay
          dataset={dataset}
          selectedLineFilter={selectedLineFilter}
          activeRoute={activeRoute}
          userLocation={userLocation}
          walkingTargetStation={walkingTargetStation}
        />

        {filteredStations.map((st) => {
          const color = lineColorLookup[st.lineId] || '#0055A5';
          const isSelected = selectedStation?.id === st.id;
          const role = activeRoute ? pinRoleFor(activeRoute, st.id) : null;
          return (
            <AdvancedMarker
              key={st.id}
              position={{
                lat: st.coordinates.lat,
                lng: st.coordinates.lng,
              }}
              onClick={() => {
                onSelectStation(st);
                onSetSheetOpen(true);
              }}
              title={`${st.officialName} (${st.lineId})`}
            >
              <div
                className="relative rounded-full flex items-center justify-center font-bold text-white shadow-md cursor-pointer m3-motion"
                style={{
                  width: isSelected || role ? 24 : 16,
                  height: isSelected || role ? 24 : 16,
                  backgroundColor: color,
                  border: role
                    ? `3px solid ${PIN_ROLE_COLORS[role]}`
                    : isSelected
                    ? '3px solid #FACC15'
                    : '2px solid #ffffff',
                  fontSize: '9px',
                }}
              >
                {st.lineId.startsWith('T') ? 'T' : ''}
                {role && (
                  <span
                    className="absolute top-full left-1/2 -translate-x-1/2 mt-0.5 whitespace-nowrap px-1.5 rounded-full text-[10px] font-bold text-white shadow"
                    style={{ backgroundColor: PIN_ROLE_COLORS[role] }}
                  >
                    {pinRoleLabel(role, lang)}
                  </span>
                )}
              </div>
            </AdvancedMarker>
          );
        })}
      </GoogleMap>
    </APIProvider>
  );

  const lineChips: { id: TransitLineId | 'ALL'; label: string; color: string }[] = [
    { id: 'ALL', label: lang === 'es' ? 'Todas (47)' : 'All (47)', color: '#0055A5' },
    { id: 'L1', label: 'L1', color: '#0055A5' },
    { id: 'L2', label: 'L2', color: '#16A34A' },
    { id: 'L2C', label: 'L2C', color: '#F59E0B' },
    { id: 'T1', label: 'T1', color: '#DC2626' },
    { id: 'T2', label: 'T2', color: '#7C3AED' },
  ];

  const googleMapsNavUrl = selectedStation
    ? `https://www.google.com/maps/dir/?api=1&destination=${selectedStation.coordinates.lat},${selectedStation.coordinates.lng}&travelmode=walking`
    : 'https://www.google.com/maps';

  const googleMapsEmbedUrl = selectedStation
    ? `https://maps.google.com/maps?q=${selectedStation.coordinates.lat},${selectedStation.coordinates.lng}&z=16&output=embed`
    : '';

  const selectedCrowdInfo = selectedStation
    ? estimateStationCrowdLevel(
        selectedStation,
        new Date(),
        communityReports[selectedStation.id]
      )
    : null;

  const selectedUrbanContext = selectedStation
    ? getStationUrbanContext(selectedStation)
    : null;

  const whatsAppShare = selectedStation
    ? buildWhatsAppArrivalMessage(selectedStation, activeRoute, lang)
    : null;

  const handleShareWhatsApp = () => {
    if (!whatsAppShare) return;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(whatsAppShare.text).catch(() => {});
    }
    onNotifyToast(
      lang === 'es'
        ? 'Mensaje de llegada copiado y listo para WhatsApp.'
        : 'Arrival message copied & ready for WhatsApp.'
    );
  };

  return (
    <div
      className="relative w-full h-full isolate overflow-hidden"
      data-testid="transit-map-canvas"
    >
      {/* 1. LIENZO CARTOGRÁFICO EDGE-TO-EDGE (100% ALTO Y ANCHO) */}
      <div
        className={`absolute inset-0 z-0 ${isDark ? 'osm-tiles-dark' : ''}`}
      >
        {mapProvider === 'GOOGLE_MAPS' && hasConfiguredGoogleKey ? (
          renderGoogleMapsCanvas()
        ) : (
          <div ref={leafletContainerRef} className="w-full h-full" />
        )}
      </div>

      {/* DEGRADADO SUPERIOR SUTIL PARA QUE EL ENCABEZADO Y CHIPS FLOTEN CON CONTRASTE PERFECTO */}
      <div
        aria-hidden="true"
        className={`pointer-events-none absolute top-0 inset-x-0 h-[168px] z-[405] ${
          isDark
            ? 'bg-gradient-to-b from-[#07090E]/90 via-[#07090E]/48 to-transparent'
            : 'bg-gradient-to-b from-slate-900/30 via-slate-900/10 to-transparent'
        }`}
      />

      {/* 2. CAPA FLOTANTE SUPERIOR: BUSCADOR OBSIDIAN GLASS + CHIPS CON FADE LATERAL */}
      <div className="absolute top-10 left-3 right-3 z-[420] flex flex-col gap-2 pointer-events-none">
        {/* Barra de Búsqueda Flotante estilo Obsidian Glass */}
        <div className="pointer-events-auto m3-glass m3-glass-surface rounded-full px-2.5 py-1.5 shadow-xl flex items-center gap-2">
          {/* Logos Oficiales Metro + Teleférico */}
          <div className="flex items-center -space-x-1.5 shrink-0 pl-0.5">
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

          {/* Input de búsqueda en vivo */}
          <div className="relative flex-1 min-w-0 flex items-center">
            <Search className="w-3.5 h-3.5 text-slate-400 shrink-0 mr-1.5" />
            <input
              type="text"
              value={searchQuery}
              onFocus={() => setIsSearchFocused(true)}
              onBlur={() => setTimeout(() => setIsSearchFocused(false), 180)}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder={lang === 'es' ? 'Buscar estación…' : 'Search station…'}
              aria-label={lang === 'es' ? 'Buscar estación en el mapa' : 'Search station on the map'}
              data-testid="map-search-input"
              className="w-full bg-transparent text-xs font-medium text-slate-900 dark:text-white placeholder:text-slate-500 dark:placeholder:text-slate-400 focus:outline-none truncate"
            />
            {searchQuery && (
              <button
                type="button"
                onClick={() => setSearchQuery('')}
                aria-label={lang === 'es' ? 'Limpiar búsqueda' : 'Clear search'}
                className="p-1 text-slate-400 hover:text-white cursor-pointer"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          {/* Botones compactos Dossier (5) + Ajustes */}
          <div className="flex items-center gap-1 shrink-0">
            <button
              type="button"
              onClick={onOpenDossier}
              data-testid="open-dossier-btn"
              aria-label={lang === 'es' ? 'Abrir Dossier y Validar 5 Estaciones' : 'Open dossier and validate 5 stations'}
              title="Dossier Técnico OPRET/FITRAM (5 Estaciones)"
              className="w-9 h-9 rounded-full bg-amber-500/20 border border-amber-400/35 text-amber-600 dark:text-amber-300 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
            >
              <FileCheck2 className="w-3.5 h-3.5" />
            </button>
            <button
              type="button"
              onClick={onOpenSettings}
              data-testid="mobile-settings-btn"
              aria-label={lang === 'es' ? 'Ajustes y Accesibilidad' : 'Settings & accessibility'}
              className="w-9 h-9 rounded-full bg-slate-200/80 dark:bg-white/10 text-slate-800 dark:text-white flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
            >
              <SlidersHorizontal className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>

        {/* Autocompletado de búsqueda flotante */}
        {isSearchFocused && searchResults.length > 0 && (
          <div className="pointer-events-auto m3-glass m3-glass-surface rounded-2xl shadow-2xl overflow-hidden divide-y divide-slate-200/60 dark:divide-white/10 m3-sheet-enter">
            {searchResults.map((st) => (
              <button
                key={st.id}
                type="button"
                onMouseDown={(e) => {
                  e.preventDefault();
                  onSelectStation(st);
                  onSetSheetOpen(true);
                  setSearchQuery('');
                  setIsSearchFocused(false);
                }}
                className="w-full px-3.5 py-2.5 flex items-center justify-between gap-2.5 text-left hover:bg-slate-200/50 dark:hover:bg-white/10 cursor-pointer"
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <span
                    className="w-7 h-7 rounded-xl text-white text-[10px] font-extrabold flex items-center justify-center shrink-0"
                    style={{ backgroundColor: lineColorLookup[st.lineId] || '#0055A5' }}
                  >
                    {st.lineId}
                  </span>
                  <div className="min-w-0">
                    <div className="text-xs font-bold text-slate-900 dark:text-white truncate">
                      {st.officialName}
                    </div>
                    <div className="text-[10px] text-slate-500 dark:text-slate-400 truncate">
                      {st.sector}
                    </div>
                  </div>
                </div>
                <MapPin className="w-3.5 h-3.5 text-sky-500 shrink-0" />
              </button>
            ))}
          </div>
        )}

        {/* Chips de Filtro por Línea + Conmutador Dual Google/OSM con máscara de desvanecimiento */}
        <div
          className="pointer-events-auto flex items-center gap-1.5 overflow-x-auto no-scrollbar mask-fade-x pr-6 pb-0.5"
          role="group"
          aria-label={lang === 'es' ? 'Filtrar líneas en el mapa' : 'Filter lines on the map'}
        >
          {lineChips.map((chip) => {
            const active = selectedLineFilter === chip.id;
            return (
              <button
                key={chip.id}
                type="button"
                onClick={() => onChangeLineFilter(chip.id)}
                aria-pressed={active}
                className={`min-h-[34px] px-3 py-1 rounded-full text-[11px] font-bold whitespace-nowrap shrink-0 flex items-center gap-1.5 shadow-md active:scale-95 m3-motion cursor-pointer ${
                  active
                    ? 'text-white'
                    : 'm3-glass m3-glass-surface text-slate-800 dark:text-slate-100'
                }`}
                style={active ? { backgroundColor: chip.color } : undefined}
              >
                <span
                  className="w-2 h-2 rounded-full shrink-0"
                  style={{ backgroundColor: active ? '#ffffff' : chip.color }}
                />
                {chip.label}
              </button>
            );
          })}

          {/* Conmutador rápido Google Maps / OSM */}
          <button
            type="button"
            onClick={() =>
              onChangeMapProvider(
                mapProvider === 'GOOGLE_MAPS' ? 'OSM_FALLBACK' : 'GOOGLE_MAPS'
              )
            }
            className="min-h-[34px] px-3 py-1 rounded-full text-[11px] font-bold whitespace-nowrap shrink-0 flex items-center gap-1.5 shadow-md m3-glass m3-glass-surface text-slate-800 dark:text-sky-300 active:scale-95 m3-motion cursor-pointer"
            title="Alternar motor cartográfico Google Maps / OpenStreetMap"
          >
            {mapProvider === 'GOOGLE_MAPS' && hasConfiguredGoogleKey ? (
              <>
                <Layers className="w-3 h-3 text-sky-400" />
                Google Maps
              </>
            ) : (
              <>
                <Compass className="w-3 h-3 text-emerald-400" />
                OSM Live
              </>
            )}
          </button>
        </div>

        <ServiceBanner
          lang={lang}
          service={serviceData}
          lines={activeRoute ? activeRoute.linesUsed : []}
          includeWeather={Boolean(activeRoute)}
          largeText={largeText}
          className="pointer-events-auto"
        />

        {/* Pill flotante de Estado GPS / Ruta Peatonal */}
        {(nearestStationInfo || walkingRouteSummary) && (
          <div className="pointer-events-auto m3-glass bg-[#0055A5]/90 border border-sky-300/30 text-white rounded-2xl px-3 py-2 text-[11px] font-semibold shadow-lg flex items-center justify-between gap-2 m3-sheet-enter">
            <div className="flex items-center gap-2 min-w-0">
              <MapPin className="w-3.5 h-3.5 text-amber-300 shrink-0" />
              <span className="truncate">
                {walkingRouteSummary
                  ? walkingRouteSummary
                  : `${nearestStationInfo?.station.officialName} (${nearestStationInfo?.station.lineId}) · ${nearestStationInfo?.distanceMeters}m (~${nearestStationInfo?.walkingMinutes} min)`}
              </span>
            </div>
            {walkingRouteSummary && (
              <button
                type="button"
                onClick={() => {
                  setWalkingRouteSummary(null);
                  setWalkingTargetStation(null);
                }}
                aria-label={lang === 'es' ? 'Cerrar aviso de caminata' : 'Close walking notice'}
                className="shrink-0 p-0.5 text-white/80 hover:text-white cursor-pointer"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>
        )}
      </div>

      {/* 3. FABs CIRCULARES TRANSLÚCIDOS (OBSIDIAN GLASS): IA, PAGO NFC RÁPIDO Y GPS */}
      {!isSheetOpen && (
        <div
          className={`absolute right-3.5 z-[420] flex flex-col items-end gap-2.5 ${
            activeRoute ? 'bottom-[250px]' : 'bottom-[168px]'
          }`}
        >
          {/* FAB Circular Pago NFC Rápido */}
          <button
            type="button"
            onClick={onOpenQuickNfc}
            data-testid="map-quick-nfc-fab"
            aria-label={lang === 'es' ? 'Pago rápido NFC en torniquete' : 'Quick NFC turnstile payment'}
            title="Pagar en Torniquete (NFC Wallet)"
            className="w-11 h-11 rounded-full obsidian-fab text-emerald-400 hover:text-emerald-300 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
          >
            <Nfc className="w-4.5 h-4.5" />
          </button>

          {/* FAB Circular Principal GPS Estación más cercana */}
          <button
            type="button"
            onClick={onRequestUserLocation}
            data-testid="gps-nearest-fab"
            aria-label={lang === 'es' ? 'Estación más cercana (GPS)' : 'Nearest station (GPS)'}
            title={lang === 'es' ? 'GPS: Estación más cercana' : 'GPS: Nearest station'}
            className="w-13 h-13 rounded-full bg-gradient-to-br from-[#0055A5] to-[#0284C7] border border-sky-300/40 text-white shadow-2xl shadow-sky-950/75 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
          >
            <Navigation className="w-5.5 h-5.5" />
          </button>
        </div>
      )}

      {/* 4. TARJETA COMPACTA FLOTANTE DE ESTACIÓN SELECCIONADA (POR ENCIMA DEL DOCK FLOTANTE) */}
      {!isSheetOpen && activeRoute && (
        <div className="absolute left-3 right-3 bottom-[96px] z-[420]">
          <RouteItineraryPanel
            route={activeRoute}
            lineColors={lineColorLookup}
            verifiedAt={dataset.lastVerifiedDate}
            lang={lang}
            onClose={onClearRoute}
          />
        </div>
      )}

      {!isSheetOpen && !activeRoute && selectedStation && (
        <div className="absolute left-3 right-3 bottom-[96px] z-[420]">
          <button
            type="button"
            onClick={() => onSetSheetOpen(true)}
            data-testid="station-preview-pill"
            className="w-full m3-glass m3-glass-surface rounded-[24px] px-3.5 py-2.5 shadow-2xl flex items-center justify-between gap-3 text-left active:scale-[0.98] m3-motion cursor-pointer"
          >
            <div className="flex items-center gap-2.5 min-w-0">
              <span
                className="w-10 h-10 rounded-2xl text-white text-xs font-extrabold flex items-center justify-center shrink-0 shadow-sm"
                style={{
                  backgroundColor:
                    lineColorLookup[selectedStation.lineId] || '#0055A5',
                }}
              >
                {selectedStation.lineId}
              </span>
              <div className="min-w-0">
                <div className="text-xs font-extrabold text-slate-900 dark:text-white truncate">
                  {selectedStation.officialName}
                </div>
                <div className="text-[11px] text-slate-500 dark:text-slate-300 truncate flex items-center gap-1.5">
                  <span className="truncate">{selectedStation.sector}</span>
                  <span>·</span>
                  <span className="font-mono-tabular text-sky-600 dark:text-sky-400 font-semibold shrink-0">
                    Metro RD${dataset.fareRules.metroSingle.amountDOP} · SIT{' '}
                    {lang === 'es' ? 'tope' : 'cap'} RD${dataset.fareRules.integratedSit.amountDOP}
                  </span>
                </div>
              </div>
            </div>
            <span className="px-2.5 py-1 rounded-full bg-[#0055A5] text-white text-[10px] font-bold shrink-0">
              {lang === 'es' ? 'Detalles' : 'Details'}
            </span>
          </button>
        </div>
      )}

      {/* 5. BOTTOM SHEET OBSIDIAN GLASS MATERIAL 3 (AL TOCAR ESTACIÓN) */}
      {isSheetOpen && selectedStation && selectedCrowdInfo && selectedUrbanContext && (
        <div className="absolute inset-x-0 bottom-[92px] z-[460] px-2.5 pb-1 pointer-events-none">
          <div
            className="pointer-events-auto m3-glass bg-white/95 dark:bg-[rgba(16,20,30,0.94)] border border-slate-200/90 dark:border-white/10 rounded-[28px] shadow-2xl max-h-[60dvh] flex flex-col overflow-hidden m3-sheet-enter"
            role="region"
            aria-label={`${lang === 'es' ? 'Detalles de estación' : 'Station details'} ${selectedStation.officialName}`}
            data-testid="station-bottom-sheet"
          >
            {/* Drag Handle Superior */}
            <div
              className="pt-2.5 pb-1 flex justify-center shrink-0 cursor-pointer"
              onClick={() => onSetSheetOpen(false)}
            >
              <div className="w-10 h-1 rounded-full bg-slate-300 dark:bg-white/25" />
            </div>

            {/* Contenido Scrollable del Bottom Sheet */}
            <div className="px-4 pb-4 pt-1 overflow-y-auto overscroll-contain flex flex-col gap-3">
              {/* Cabecera Estación */}
              <div className="flex items-start justify-between gap-2.5">
                <div className="flex items-center gap-2.5 min-w-0">
                  <span
                    className="w-11 h-11 rounded-2xl text-white text-sm font-extrabold flex items-center justify-center shrink-0 shadow-md"
                    style={{
                      backgroundColor:
                        lineColorLookup[selectedStation.lineId] || '#0055A5',
                    }}
                  >
                    {selectedStation.lineId}
                  </span>
                  <div className="min-w-0">
                    <div className="text-[11px] font-semibold text-slate-500 dark:text-slate-400 truncate">
                      {selectedStation.lineId} · Parada #{selectedStation.order} ·{' '}
                      {selectedStation.sector}
                    </div>
                    <h2 className="text-base font-extrabold text-slate-900 dark:text-white leading-tight truncate">
                      {selectedStation.officialName}
                    </h2>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => onSetSheetOpen(false)}
                  aria-label={lang === 'es' ? 'Cerrar ficha de estación' : 'Close station sheet'}
                  className="w-10 h-10 rounded-full bg-slate-100 dark:bg-[#171C28] text-slate-600 dark:text-slate-300 flex items-center justify-center shrink-0 active:scale-95 m3-motion cursor-pointer"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>

              {acceptsContactless(serviceData, selectedStation.id) && serviceData && (
                <div
                  className="rounded-2xl bg-sky-50 dark:bg-sky-950/30 border border-sky-300/60 dark:border-sky-500/30 p-3 flex items-start gap-2"
                  data-testid="contactless-badge"
                >
                  <CreditCard className="w-4 h-4 text-sky-600 dark:text-sky-300 shrink-0 mt-0.5" />
                  <div className="min-w-0">
                    <div className="text-xs font-bold text-slate-900 dark:text-white">
                      {lang === 'es'
                        ? 'Acepta tarjeta bancaria sin contacto (piloto)'
                        : 'Accepts contactless bank cards (pilot)'}
                    </div>
                    <p className="text-[11px] text-slate-600 dark:text-slate-300 leading-snug">
                      {lang === 'es' ? serviceData.contactless.noteEs : serviceData.contactless.noteEn}
                    </p>
                  </div>
                </div>
              )}

              {/* TERMÓMETRO DE AFLUENCIA ("¿CÓMO ESTÁ LA FILA?") + REPORTE COMUNITARIO */}
              <div
                className="rounded-2xl bg-slate-100/90 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 p-3 flex flex-col gap-2"
                data-testid="station-crowd-thermometer"
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-1.5 text-[11px] font-bold text-slate-900 dark:text-white">
                    <Users className="w-3.5 h-3.5 text-sky-400" />
                    <span>{lang === 'es' ? '¿Cómo está la fila?' : 'Queue Status'}</span>
                  </div>
                  <span
                    className={`px-2 py-0.5 rounded-full text-[10px] font-bold border ${
                      selectedCrowdInfo.level === 'HORA_PICO'
                        ? 'bg-rose-500/15 border-rose-500/35 text-rose-500 dark:text-rose-300'
                        : selectedCrowdInfo.level === 'MODERADO'
                        ? 'bg-amber-500/15 border-amber-500/35 text-amber-600 dark:text-amber-300'
                        : 'bg-emerald-500/15 border-emerald-500/35 text-emerald-600 dark:text-emerald-300'
                    }`}
                  >
                    {lang === 'es' ? selectedCrowdInfo.labelEs : selectedCrowdInfo.labelEn} ·{' '}
                    {selectedCrowdInfo.waitMinutesEst}
                  </span>
                </div>

                <div className="grid grid-cols-2 gap-1.5">
                  <button
                    type="button"
                    data-testid="report-crowd-btn"
                    onClick={() => {
                      const nextLevel: CrowdLevel =
                        selectedCrowdInfo.level === 'HORA_PICO' ? 'FLUIDO' : 'HORA_PICO';
                      onReportStationCondition(selectedStation.id, {
                        crowdOverride: nextLevel,
                      });
                    }}
                    className="min-h-[34px] px-2.5 py-1 rounded-xl bg-white dark:bg-[#10141E] border border-slate-200/70 dark:border-white/8 text-[10px] font-bold text-slate-700 dark:text-slate-200 active:scale-95 m3-motion cursor-pointer"
                  >
                    {selectedCrowdInfo.level === 'HORA_PICO'
                      ? lang === 'es'
                        ? 'Marcar fila fluida'
                        : 'Mark smooth queue'
                      : lang === 'es'
                      ? 'Reportar fila larga'
                      : 'Report long queue'}
                  </button>
                  <button
                    type="button"
                    data-testid="report-elevator-btn"
                    onClick={() =>
                      onReportStationCondition(selectedStation.id, {
                        elevatorIssue: !selectedCrowdInfo.elevatorIssue,
                      })
                    }
                    className={`min-h-[34px] px-2.5 py-1 rounded-xl border text-[10px] font-bold flex items-center justify-center gap-1 active:scale-95 m3-motion cursor-pointer ${
                      selectedCrowdInfo.elevatorIssue
                        ? 'bg-rose-500/20 border-rose-400/40 text-rose-500 dark:text-rose-300'
                        : 'bg-white dark:bg-[#10141E] border-slate-200/70 dark:border-white/8 text-slate-700 dark:text-slate-200'
                    }`}
                  >
                    <AlertTriangle className="w-3 h-3 shrink-0" />
                    {selectedCrowdInfo.elevatorIssue
                      ? lang === 'es'
                        ? 'Ascensor reportado'
                        : 'Elevator flagged'
                      : lang === 'es'
                      ? 'Ascensor dañado'
                      : 'Flag elevator'}
                  </button>
                </div>
              </div>

              {/* SALIDAS URBANAS REALES Y PUNTOS DE REFERENCIA DE SANTO DOMINGO */}
              <div className="rounded-2xl bg-slate-100/90 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 p-3 flex flex-col gap-1.5">
                <div className="text-[11px] font-bold text-slate-900 dark:text-white flex items-center gap-1.5">
                  <Building2 className="w-3.5 h-3.5 text-emerald-400" />
                  {lang === 'es'
                    ? 'Salidas y Puntos Cercanos'
                    : 'Urban Exits & Landmarks'}
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {selectedUrbanContext.landmarks.map((lm, i) => (
                    <span
                      key={i}
                      className="px-2 py-0.5 rounded-lg bg-white dark:bg-[#10141E] border border-slate-200/70 dark:border-white/8 text-[10px] font-semibold text-slate-700 dark:text-slate-200"
                    >
                      {lm}
                    </span>
                  ))}
                </div>
                <div className="text-[10px] text-sky-600 dark:text-sky-300 font-medium">
                  {selectedUrbanContext.corridors.join(' · ')}
                </div>
              </div>

              {/* BOTÓN "AVISAR LLEGADA (WHATSAPP)" + NAVEGACIÓN GOOGLE MAPS */}
              <div className="flex flex-col gap-2">
                <div className="flex items-center gap-2">
                  <a
                    href={googleMapsNavUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    onClick={() => handleComputeWalkingRoute(selectedStation)}
                    data-testid="start-navigation-btn"
                    className="flex-1 min-h-[42px] px-3 py-2 rounded-2xl bg-[#0055A5] hover:bg-[#0066C4] text-white text-xs font-bold flex items-center justify-center gap-1.5 shadow-md active:scale-95 m3-motion"
                  >
                    <Navigation className="w-3.5 h-3.5" />
                    {lang === 'es' ? 'Iniciar navegación' : 'Start Navigation'}
                    <ExternalLink className="w-3 h-3 opacity-80" />
                  </a>
                  <button
                    type="button"
                    onClick={() => setShowGoogleEmbed((prev) => !prev)}
                    data-testid="toggle-gmaps-embed-btn"
                    className={`min-h-[42px] px-3 py-2 rounded-2xl text-xs font-bold border flex items-center gap-1.5 active:scale-95 m3-motion cursor-pointer ${
                      showGoogleEmbed
                        ? 'bg-sky-500/20 border-sky-400/50 text-sky-700 dark:text-sky-300'
                        : 'bg-slate-100 dark:bg-[#171C28] border-slate-200 dark:border-white/10 text-slate-800 dark:text-slate-200'
                    }`}
                  >
                    <Layers className="w-3.5 h-3.5 text-sky-500" />
                    Maps
                  </button>
                </div>

                {whatsAppShare && (
                  <a
                    href={whatsAppShare.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    onClick={handleShareWhatsApp}
                    data-testid="whatsapp-arrival-btn"
                    className="w-full min-h-[40px] px-3.5 py-2 rounded-2xl bg-emerald-600/18 hover:bg-emerald-600/28 border border-emerald-500/35 text-emerald-700 dark:text-emerald-300 text-xs font-bold flex items-center justify-center gap-1.5 active:scale-95 m3-motion"
                  >
                    <MessageCircle className="w-4 h-4 shrink-0" />
                    {lang === 'es'
                      ? 'Avisar llegada (WhatsApp)'
                      : 'Share Arrival (WhatsApp)'}
                  </a>
                )}

                {showGoogleEmbed && (
                  <div className="rounded-2xl overflow-hidden border border-slate-200 dark:border-white/12 bg-[#07090E] shadow-inner h-[165px] m3-sheet-enter">
                    <iframe
                      title={`Google Maps — ${selectedStation.officialName}`}
                      src={googleMapsEmbedUrl}
                      loading="lazy"
                      referrerPolicy="no-referrer-when-downgrade"
                      className="w-full h-full border-0"
                    />
                  </div>
                )}
              </div>

              {/* Coordenadas GPS y Distancia a la Vía */}
              <div className="rounded-2xl bg-slate-100/90 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 p-3 text-[11px] flex flex-col gap-1">
                <div className="flex items-center justify-between">
                  <span className="text-slate-500 dark:text-slate-400">
                    Coordenadas GPS:
                  </span>
                  <span className="font-mono-tabular font-semibold text-slate-900 dark:text-white">
                    {selectedStation.coordinates.lat.toFixed(5)},{' '}
                    {selectedStation.coordinates.lng.toFixed(5)}
                  </span>
                </div>
                <div className="flex items-center justify-between">
                  <span className="text-slate-500 dark:text-slate-400">
                    Distancia a la vía:
                  </span>
                  <span className="font-mono-tabular font-bold text-emerald-600 dark:text-emerald-400">
                    {selectedStation.distanceToTrackMeters.toFixed(1)} m
                  </span>
                </div>
                <div className="text-[10px] text-slate-500 dark:text-slate-400 pt-0.5 leading-snug">
                  {selectedStation.coordinateSource}
                </div>
              </div>

              {/* Accesibilidad Ley 5-13 */}
              <div className="rounded-2xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 p-3 text-xs">
                <div className="font-bold text-slate-900 dark:text-white flex items-center gap-1.5 mb-1">
                  <Accessibility className="w-3.5 h-3.5 text-sky-500" />
                  {lang === 'es'
                    ? 'Accesibilidad Universal (Ley 5-13)'
                    : 'Universal Accessibility (Law 5-13)'}
                </div>
                <p className="text-[11px] text-slate-600 dark:text-slate-300 leading-snug">
                  {pendingNoteLine(
                    lang === 'es'
                      ? selectedStation.accessibility.statusNoteEs
                      : selectedStation.accessibility.statusNoteEn,
                    lang
                  )}
                </p>
                <div className="mt-1.5 flex flex-wrap gap-2 text-[10px] font-semibold text-slate-700 dark:text-slate-300">
                  <span>
                    {selectedStation.accessibility.hasElevator
                      ? '✓ Ascensor'
                      : '• Sin ascensor'}
                  </span>
                  <span>·</span>
                  <span>
                    {selectedStation.accessibility.hasRamp ? '✓ Rampa' : '• Acceso nivel'}
                  </span>
                  <span>·</span>
                  <span>
                    {selectedStation.accessibility.hasTactilePaving
                      ? '✓ Piso podotáctil'
                      : '• Señalización'}
                  </span>
                </div>
              </div>

              {/* Conexiones SIT */}
              {selectedStation.connections.length > 0 && (
                <div className="flex flex-col gap-1.5">
                  <div className="text-[11px] font-bold text-slate-500 dark:text-slate-400">
                    {lang === 'es'
                      ? 'Conexiones e Intermodalidad SIT'
                      : 'SIT Connections & Transfers'}
                  </div>
                  {selectedStation.connections.map((conn, idx) => (
                    <div
                      key={idx}
                      className="rounded-xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 px-3 py-2 text-[11px]"
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="font-bold text-slate-900 dark:text-white">
                          {conn.corridorName || `Línea ${conn.targetLineId}`}
                        </span>
                        <span className="text-[10px] font-mono-tabular font-bold text-emerald-600 dark:text-emerald-400">
                          {conn.transferType === 'INTERNAL_FREE'
                            ? 'Gratis'
                            : `${conn.walkingMinutes} min`}
                        </span>
                      </div>
                      <p className="text-slate-600 dark:text-slate-400 text-[10px] mt-0.5 leading-snug">
                        {pendingNoteLine(lang === 'es' ? conn.notesEs : conn.notesEn, lang)}
                      </p>
                    </div>
                  ))}
                </div>
              )}

              {/* Acciones Secundarias: Ruta a Pie en Mapa, Validar Estación y Preguntar IA */}
              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  onClick={() => handleComputeWalkingRoute(selectedStation)}
                  className="min-h-[40px] px-3 py-2 rounded-2xl bg-slate-100 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 hover:bg-slate-200 dark:hover:bg-white/10 text-slate-800 dark:text-white text-[11px] font-bold flex items-center justify-center gap-1.5 active:scale-95 m3-motion cursor-pointer"
                >
                  <Footprints className="w-3.5 h-3.5 text-sky-400" />
                  {lang === 'es' ? 'Trazar a pie' : 'Walk route'}
                </button>
                <button
                  type="button"
                  onClick={() => onOpenValidationModal(selectedStation)}
                  className="min-h-[40px] px-3 py-2 rounded-2xl bg-emerald-500/15 border border-emerald-500/35 text-emerald-700 dark:text-emerald-300 text-[11px] font-bold flex items-center justify-center gap-1.5 active:scale-95 m3-motion cursor-pointer"
                >
                  <CheckCircle2 className="w-3.5 h-3.5" />
                  {lang === 'es' ? 'Validar GPS' : 'Validate GPS'}
                </button>
              </div>

              <button
                type="button"
                onClick={() => onAskAiAboutStation(selectedStation)}
                className="w-full min-h-[42px] px-3.5 py-2 rounded-2xl bg-gradient-to-r from-[#0055A5] to-[#16A34A] text-white text-xs font-bold flex items-center justify-center gap-1.5 shadow-md active:scale-95 m3-motion cursor-pointer"
              >
                <Sparkles className="w-4 h-4" />
                {lang === 'es'
                  ? `Preguntar a la IA sobre ${selectedStation.officialName}`
                  : `Ask AI about ${selectedStation.officialName}`}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
