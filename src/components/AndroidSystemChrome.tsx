/**
 * @file AndroidSystemChrome.tsx
 * @description Interfaz del sistema Android Puro (Material Design 3):
 * - Barra de estado superior con hora real de Santo Domingo (AST / UTC-4),
 *   espacio reservado para la cámara punch-hole, señal 5G, Wi-Fi real y batería.
 * - Barra inferior de gestos (Gesture Pill) translúcida.
 */

import React, { useEffect, useState } from 'react';
import { Timer } from 'lucide-react';

interface AndroidStatusBarProps {
  isOnline: boolean;
  isDark: boolean;
  transparentOverMap?: boolean;
  activeTimerFormatted?: string | null;
  onClickTimer?: () => void;
}

function getSantoDomingoTime(): string {
  try {
    return new Intl.DateTimeFormat('es-DO', {
      timeZone: 'America/Santo_Domingo',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    }).format(new Date());
  } catch {
    const now = new Date();
    return `${String(now.getHours()).padStart(2, '0')}:${String(
      now.getMinutes()
    ).padStart(2, '0')}`;
  }
}

export const AndroidStatusBar: React.FC<AndroidStatusBarProps> = ({
  isOnline,
  isDark,
  transparentOverMap = false,
  activeTimerFormatted,
  onClickTimer,
}) => {
  const [sdTime, setSdTime] = useState<string>(getSantoDomingoTime);

  useEffect(() => {
    const interval = setInterval(() => {
      setSdTime(getSantoDomingoTime());
    }, 15000);
    return () => clearInterval(interval);
  }, []);

  const textColorClass =
    transparentOverMap || isDark ? 'text-white' : 'text-slate-900';

  return (
    <div
      className={`h-9 px-5 flex items-center justify-between select-none shrink-0 z-50 ${textColorClass} ${
        transparentOverMap
          ? 'bg-gradient-to-b from-[#0F1115]/85 via-[#0F1115]/45 to-transparent'
          : isDark
          ? 'bg-[#0F1115]'
          : 'bg-slate-50'
      }`}
      aria-label="Barra de estado Android"
    >
      {/* Izquierda: Hora real AST Santo Domingo + temporizador activo si corre */}
      <div className="flex items-center gap-2 min-w-0">
        <span
          className="text-[12px] font-semibold tracking-tight font-mono-tabular"
          data-testid="android-ast-clock"
          title="Hora oficial de Santo Domingo (AST)"
        >
          {sdTime}
        </span>
        {activeTimerFormatted && (
          <button
            type="button"
            onClick={onClickTimer}
            className="flex items-center gap-1 px-1.5 py-0.5 rounded-full bg-amber-500 text-slate-950 font-mono-tabular font-bold text-[10px] leading-none active:scale-95 m3-motion cursor-pointer"
          >
            <Timer className="w-2.5 h-2.5" />
            {activeTimerFormatted}
          </button>
        )}
      </div>

      {/* Centro reservado para cámara Punch-Hole en escritorio */}
      <div className="w-8 shrink-0" aria-hidden="true" />

      {/* Derecha: Señal 5G + Wi-Fi + Batería vectoriales minimalistas */}
      <div className="flex items-center gap-1.5 shrink-0">
        <span className="text-[10px] font-bold tracking-tight opacity-90">5G</span>

        {/* Signal Bars SVG */}
        <svg
          width="13"
          height="11"
          viewBox="0 0 14 12"
          fill="currentColor"
          className="opacity-90"
          aria-hidden="true"
        >
          <rect x="0.5" y="8" width="2.2" height="3.5" rx="0.6" />
          <rect x="4" y="5.8" width="2.2" height="5.7" rx="0.6" />
          <rect x="7.5" y="3.4" width="2.2" height="8.1" rx="0.6" />
          <rect x="11" y="1" width="2.2" height="10.5" rx="0.6" />
        </svg>

        {/* Wi-Fi SVG (refleja conectividad real) */}
        <svg
          width="13"
          height="11"
          viewBox="0 0 16 12"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.7"
          strokeLinecap="round"
          className={isOnline ? 'opacity-95' : 'opacity-35'}
          aria-label={isOnline ? 'Wi-Fi conectado' : 'Sin conexión'}
        >
          <path d="M1.5 4.3C5.2 1.1 10.8 1.1 14.5 4.3" />
          <path d="M4.2 7C6.4 5.1 9.6 5.1 11.8 7" />
          <circle cx="8" cy="10.2" r="1.1" fill="currentColor" stroke="none" />
        </svg>

        {/* Battery SVG */}
        <div className="flex items-center gap-0.5 opacity-95">
          <svg
            width="19"
            height="10"
            viewBox="0 0 22 11"
            fill="none"
            aria-hidden="true"
          >
            <rect
              x="0.75"
              y="0.75"
              width="18"
              height="9.5"
              rx="2.5"
              stroke="currentColor"
              strokeWidth="1.3"
            />
            <rect
              x="2.6"
              y="2.6"
              width="13.5"
              height="5.8"
              rx="1.2"
              fill="currentColor"
            />
            <path
              d="M20.2 3.5V7.5"
              stroke="currentColor"
              strokeWidth="1.6"
              strokeLinecap="round"
            />
          </svg>
        </div>
      </div>
    </div>
  );
};

export const AndroidGestureBar: React.FC<{ isDark: boolean }> = ({ isDark }) => {
  return (
    <div
      className={`h-5 w-full flex items-center justify-center shrink-0 pointer-events-none select-none pb-safe ${
        isDark ? 'bg-transparent' : 'bg-transparent'
      }`}
      aria-hidden="true"
    >
      <div
        className={`w-28 h-[4px] rounded-full ${
          isDark ? 'bg-white/45' : 'bg-slate-900/35'
        }`}
      />
    </div>
  );
};
