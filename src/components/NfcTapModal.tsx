/**
 * @file NfcTapModal.tsx
 * @description Modal full-blur estilo Google Wallet / Apple Pay para simulación de pago NFC
 * ("Acercar al Torniquete") con ondas concéntricas, selector de tarifa (RD$20 / RD$0 / RD$35),
 * vibración háptica (`navigator.vibrate`), validación animada con check verde, descuento
 * automático de saldo y activación automática del cronómetro SIT de 90 minutos.
 */

import React, { useEffect, useState } from 'react';
import {
  AlertCircle,
  CheckCircle2,
  Nfc,
  Sparkles,
  Timer,
  Wifi,
  X,
} from 'lucide-react';
import {
  NfcScenarioId,
  WalletCard,
} from '../utils/commuterUtils';

interface NfcTapModalProps {
  isOpen: boolean;
  onClose: () => void;
  card: WalletCard | null;
  stationName: string;
  onSimulateTap: (scenario: NfcScenarioId) => {
    success: boolean;
    errorEs?: string;
    chargedDOP: number;
    shouldStart90MinTimer: boolean;
  };
  lang: 'es' | 'en';
}

export const NfcTapModal: React.FC<NfcTapModalProps> = ({
  isOpen,
  onClose,
  card,
  stationName,
  onSimulateTap,
  lang,
}) => {
  const [scenario, setScenario] = useState<NfcScenarioId>('METRO_20');
  const [tapState, setTapState] = useState<'READY' | 'VALIDATING' | 'SUCCESS' | 'ERROR'>('READY');
  const [feedbackMsg, setFeedbackMsg] = useState<string>('');
  const [startedTimer, setStartedTimer] = useState<boolean>(false);

  useEffect(() => {
    if (isOpen) {
      setTapState('READY');
      setFeedbackMsg('');
      setStartedTimer(false);
      if (card?.type === 'SIT_INTEGRADA') {
        setScenario('SIT_35');
      } else {
        setScenario('METRO_20');
      }
    }
  }, [isOpen, card?.id, card?.type]);

  if (!isOpen || !card) return null;

  const scenarios: {
    id: NfcScenarioId;
    titleEs: string;
    titleEn: string;
    priceLabel: string;
    hintEs: string;
  }[] = [
    {
      id: 'METRO_20',
      titleEs: 'Torniquete Metro / Telef.',
      titleEn: 'Metro / Cable Car Gate',
      priceLabel: 'RD$20',
      hintEs: 'Viaje oficial red interna',
    },
    {
      id: 'FREE_TRANSFER_0',
      titleEs: 'Transbordo Gratuito',
      titleEn: 'Free Transfer',
      priceLabel: 'RD$0',
      hintEs: 'L1↔L2 · L2↔T1 · L2C↔T2',
    },
    {
      id: 'SIT_35',
      titleEs: 'Corredor SIT Integrado',
      titleEn: 'SIT Integrated Corridor',
      priceLabel: 'RD$35',
      hintEs: 'Tope integrado · ventana de 90 min',
    },
  ];

  const handleTriggerTap = () => {
    if (tapState === 'VALIDATING') return;
    setTapState('VALIDATING');

    if (typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function') {
      try {
        navigator.vibrate([40, 30, 60]);
      } catch {
        // ignore unsupported browser vibration policies
      }
    }

    setTimeout(() => {
      const outcome = onSimulateTap(scenario);
      if (outcome.success) {
        setTapState('SUCCESS');
        setStartedTimer(outcome.shouldStart90MinTimer);
        setFeedbackMsg(
          outcome.chargedDOP === 0
            ? lang === 'es'
              ? `Transbordo validado sin costo adicional en ${stationName}.`
              : `Free transfer validated at ${stationName}.`
            : lang === 'es'
            ? `Pago de RD$${outcome.chargedDOP}.00 aprobado en ${stationName}. ¡Buen viaje!`
            : `RD$${outcome.chargedDOP}.00 payment approved at ${stationName}. Have a safe trip!`
        );
      } else {
        setTapState('ERROR');
        setFeedbackMsg(
          outcome.errorEs ||
            (lang === 'es' ? 'No se pudo completar el pago NFC.' : 'Could not complete NFC tap.')
        );
      }
    }, 340);
  };

  return (
    <div
      className="absolute inset-0 z-[980] bg-[#04060A]/88 backdrop-blur-2xl flex flex-col justify-between p-4 pb-6 m3-sheet-enter overflow-y-auto"
      role="dialog"
      aria-modal="true"
      aria-label="Simulación de Pago NFC en Torniquete"
      data-testid="nfc-tap-modal"
    >
      {/* Cabecera Modal NFC */}
      <div className="flex items-center justify-between gap-2 pt-1 shrink-0">
        <div className="flex items-center gap-2">
          <span className="w-8 h-8 rounded-full bg-sky-500/20 border border-sky-400/35 text-sky-300 flex items-center justify-center">
            <Nfc className="w-4 h-4" />
          </span>
          <div>
            <h2 className="text-sm font-extrabold text-white leading-tight">
              {lang === 'es' ? 'Pagar con NFC' : 'Pay with NFC'}
            </h2>
            <p className="text-[10px] text-slate-400">
              {lang === 'es' ? `Estación: ${stationName}` : `Station: ${stationName}`}
            </p>
          </div>
        </div>
        <button
          type="button"
          onClick={onClose}
          aria-label="Cerrar pago NFC"
          className="w-9 h-9 rounded-full bg-white/10 hover:bg-white/20 text-slate-200 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
        >
          <X className="w-4 h-4" />
        </button>
      </div>

      {/* Tarjeta Elevada con Resplandor + Ondas NFC Concéntricas */}
      <div className="flex flex-col items-center justify-center gap-5 my-3">
        {/* Tarjeta Contactless Elevada */}
        <div
          className="w-full max-w-[330px] rounded-[24px] p-5 text-white relative overflow-hidden border border-white/20 shadow-[0_24px_55px_rgba(0,85,165,0.38)]"
          style={{
            background: `linear-gradient(135deg, ${card.gradientFrom} 0%, ${card.gradientTo} 100%)`,
          }}
        >
          <div
            className="pointer-events-none absolute -top-12 -right-12 w-40 h-40 rounded-full blur-2xl opacity-35"
            style={{ backgroundColor: card.accentHex }}
          />
          <div className="flex items-start justify-between gap-2 relative z-10">
            <div>
              <span className="text-[10px] font-bold uppercase tracking-widest text-white/75">
                {card.networkLabel}
              </span>
              <div className="text-base font-extrabold tracking-tight mt-0.5">
                {card.title}
              </div>
            </div>
            <Wifi className="w-5 h-5 rotate-90 text-white/85 shrink-0" />
          </div>

          <div className="mt-6 flex items-end justify-between relative z-10">
            <div>
              <div className="text-[10px] text-white/70 uppercase tracking-wider">
                {lang === 'es' ? 'Saldo disponible' : 'Available balance'}
              </div>
              <div
                className="text-2xl font-extrabold font-mono-tabular tracking-tight"
                data-testid="nfc-modal-balance"
              >
                RD${card.balanceDOP.toFixed(2)}
              </div>
            </div>
            <div className="text-xs font-mono-tabular text-white/80">
              {card.maskedSerial}
            </div>
          </div>
        </div>

        {/* Sensor NFC Interactivo con Ondas Concéntricas / Check Verde */}
        <button
          type="button"
          onClick={handleTriggerTap}
          data-testid="nfc-sensor-circle-btn"
          aria-label="Acercar al lector NFC del torniquete"
          className="relative w-28 h-28 rounded-full flex items-center justify-center cursor-pointer active:scale-95 m3-motion focus:outline-none"
        >
          {tapState === 'READY' && (
            <>
              <span className="absolute inset-0 rounded-full border-2 border-sky-400/55 nfc-ripple-1" />
              <span className="absolute inset-0 rounded-full border-2 border-sky-400/45 nfc-ripple-2" />
              <span className="absolute inset-0 rounded-full border-2 border-emerald-400/35 nfc-ripple-3" />
            </>
          )}

          <div
            className={`relative z-10 w-20 h-20 rounded-full flex flex-col items-center justify-center border shadow-2xl m3-motion ${
              tapState === 'SUCCESS'
                ? 'bg-emerald-500 border-emerald-300 text-white scale-105'
                : tapState === 'ERROR'
                ? 'bg-rose-600 border-rose-300 text-white'
                : 'bg-[#10141E] border-sky-400/50 text-sky-300'
            }`}
          >
            {tapState === 'SUCCESS' ? (
              <CheckCircle2 className="w-10 h-10" />
            ) : tapState === 'ERROR' ? (
              <AlertCircle className="w-9 h-9" />
            ) : (
              <>
                <Nfc className="w-8 h-8" />
                <span className="text-[9px] font-bold uppercase tracking-wider mt-0.5 text-sky-200">
                  {tapState === 'VALIDATING' ? '...' : 'NFC'}
                </span>
              </>
            )}
          </div>
        </button>

        {/* Mensaje de Estado */}
        <div className="text-center px-2 min-h-[38px]">
          {tapState === 'READY' && (
            <p className="text-xs text-slate-300">
              {lang === 'es'
                ? 'Acerca tu teléfono al lector del torniquete o toca el ícono para simular el pago.'
                : 'Hold your phone near the turnstile reader or tap the icon to simulate payment.'}
            </p>
          )}
          {tapState === 'SUCCESS' && (
            <div className="flex flex-col items-center gap-1.5">
              <p
                className="text-xs font-bold text-emerald-300"
                data-testid="nfc-success-msg"
              >
                {feedbackMsg}
              </p>
              {startedTimer && (
                <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-amber-500/20 border border-amber-400/35 text-amber-300 text-[10px] font-bold">
                  <Timer className="w-3 h-3" />
                  Cronómetro SIT de 90 min activado automáticamente
                </span>
              )}
            </div>
          )}
          {tapState === 'ERROR' && (
            <p className="text-xs font-bold text-rose-300">{feedbackMsg}</p>
          )}
        </div>
      </div>

      {/* Selector de Escenario + Botón Principal Simular Toque */}
      <div className="flex flex-col gap-2.5 shrink-0">
        <div className="text-[10px] font-bold uppercase tracking-wider text-slate-400 px-1">
          {lang === 'es' ? 'Escenario de prueba en lector' : 'Turnstile reader scenario'}
        </div>
        <div className="grid grid-cols-3 gap-1.5">
          {scenarios.map((sc) => {
            const active = scenario === sc.id;
            return (
              <button
                key={sc.id}
                type="button"
                onClick={() => {
                  setScenario(sc.id);
                  setTapState('READY');
                  setFeedbackMsg('');
                }}
                data-testid={`nfc-scenario-${sc.id}`}
                className={`p-2.5 rounded-2xl border text-left m3-motion active:scale-95 cursor-pointer ${
                  active
                    ? 'bg-sky-500/20 border-sky-400/60 text-white'
                    : 'bg-[#10141E] border-white/10 text-slate-300'
                }`}
              >
                <div className="text-sm font-extrabold font-mono-tabular text-sky-300">
                  {sc.priceLabel}
                </div>
                <div className="text-[10px] font-bold leading-tight mt-0.5 line-clamp-2">
                  {lang === 'es' ? sc.titleEs : sc.titleEn}
                </div>
              </button>
            );
          })}
        </div>

        <button
          type="button"
          onClick={tapState === 'SUCCESS' ? onClose : handleTriggerTap}
          data-testid="simulate-nfc-tap-btn"
          className={`w-full min-h-[48px] rounded-2xl text-xs font-extrabold flex items-center justify-center gap-2 shadow-xl m3-motion active:scale-95 cursor-pointer ${
            tapState === 'SUCCESS'
              ? 'bg-emerald-600 hover:bg-emerald-500 text-white'
              : 'bg-gradient-to-r from-[#0055A5] to-[#16A34A] text-white'
          }`}
        >
          {tapState === 'SUCCESS' ? (
            <>
              <CheckCircle2 className="w-4 h-4" />
              {lang === 'es' ? 'Listo · Volver a Billetera' : 'Done · Back to Wallet'}
            </>
          ) : (
            <>
              <Sparkles className="w-4 h-4" />
              {lang === 'es' ? 'Simular toque en lector' : 'Simulate reader tap'}
            </>
          )}
        </button>
      </div>
    </div>
  );
};
