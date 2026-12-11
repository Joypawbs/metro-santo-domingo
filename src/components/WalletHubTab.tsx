/**
 * @file WalletHubTab.tsx
 * @description Módulo Billetera SIT (Apple / Google Wallet style) con:
 * - Selector segmentado superior: `Mis Tarjetas` | `Tarifas y 90m`
 * - Stack interactivo 3D de tarjetas con físicas de resorte y brillo especular/holográfico
 * - 3 tarjetas oficiales precargadas (Metro SDGO OPRET, SIT Integrada 90m, Visa Contactless)
 * - Simulación de recarga rápida (RD$100, RD$200, Multi 10 RD$185, Multi 20 RD$360)
 * - Vinculación de tarjetas (+ Vincular tarjeta) vía Escaneo NFC Simulado o Ingreso Manual con vista 3D en vivo
 * - Monitor en vivo de "Último Tren" (Metro / Teleférico AST) + aviso climático del Teleférico
 * - Historial de actividad persistente en localStorage
 */

import React, { useMemo, useState } from 'react';
import {
  ArrowDownLeft,
  ArrowUpRight,
  CheckCircle2,
  Clock,
  CloudLightning,
  CreditCard,
  Nfc,
  Plus,
  ReceiptText,
  Sparkles,
  Timer,
  Wallet,
  Wifi,
  X,
} from 'lucide-react';
import { OfficialTransitNetworkDataset } from '../data/officialTransitData';
import { calculateTransferWindowStatus } from '../utils/transitEngine';
import {
  createLinkedCard,
  getSantoDomingoServiceStatus,
  TopUpOption,
  WALLET_TOPUP_OPTIONS,
  WalletActivityItem,
  WalletCard,
  WalletCardType,
} from '../utils/commuterUtils';
import { FaresAndTimerTab } from './FaresAndTimerTab';

interface WalletHubTabProps {
  dataset: OfficialTransitNetworkDataset;
  cards: WalletCard[];
  selectedCardId: string;
  onSelectCard: (cardId: string) => void;
  activity: WalletActivityItem[];
  onOpenNfcModal: () => void;
  onTopUpCard: (cardId: string, option: TopUpOption) => void;
  onAddCard: (newCard: WalletCard) => void;
  timerStartedAtMs: number | null;
  onStartTimer: () => void;
  onResetTimer: () => void;
  onSpeakText: (text: string) => void;
  isSpeakingTts: boolean;
  initialSubTab?: 'CARDS' | 'FARES';
  lang: 'es' | 'en';
  verifiedStaleAfterDays?: number;
}

export const WalletHubTab: React.FC<WalletHubTabProps> = ({
  dataset,
  cards,
  selectedCardId,
  onSelectCard,
  activity,
  onOpenNfcModal,
  onTopUpCard,
  onAddCard,
  timerStartedAtMs,
  onStartTimer,
  onResetTimer,
  onSpeakText,
  isSpeakingTts,
  initialSubTab = 'CARDS',
  lang,
  verifiedStaleAfterDays,
}) => {
  const [subTab, setSubTab] = useState<'CARDS' | 'FARES'>(initialSubTab);

  React.useEffect(() => {
    setSubTab(initialSubTab);
  }, [initialSubTab]);

  const [sheenPos, setSheenPos] = useState<{ x: number; y: number }>({ x: 50, y: 35 });

  // Recarga rápida modal state
  const [isTopUpOpen, setIsTopUpOpen] = useState(false);
  const [lastReceipt, setLastReceipt] = useState<string | null>(null);

  // Vincular tarjeta modal state
  const [isLinkOpen, setIsLinkOpen] = useState(false);
  const [linkMode, setLinkMode] = useState<'NFC_SCAN' | 'MANUAL'>('NFC_SCAN');
  const [isScanningNfc, setIsScanningNfc] = useState(false);
  const [draftTitle, setDraftTitle] = useState('Mi Tarjeta SIT');
  const [draftLast4, setDraftLast4] = useState('6208');
  const [draftType, setDraftType] = useState<WalletCardType>('SIT_INTEGRADA');
  const [draftColor, setDraftColor] = useState<'BLUE' | 'EMERALD' | 'OBSIDIAN' | 'CRIMSON'>('EMERALD');

  const selectedCard = useMemo(
    () => cards.find((c) => c.id === selectedCardId) || cards[0],
    [cards, selectedCardId]
  );

  // Apple / Google Wallet fan order: unselected cards peek cleanly above; selected card sits in front at the bottom
  const orderedStack = useMemo(() => {
    const active = cards.find((c) => c.id === selectedCardId) || cards[0];
    if (!active) return [];
    const rest = cards.filter((c) => c.id !== active.id);
    return [...rest, active];
  }, [cards, selectedCardId]);

  const timerStatus = calculateTransferWindowStatus(
    timerStartedAtMs,
    Date.now(),
    dataset.fareRules.integratedSit.transferWindowMinutes
  );

  const serviceStatus = useMemo(
    () => getSantoDomingoServiceStatus(new Date(), lang),
    [lang]
  );

  const handleCardPointerMove = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const x = Math.round(((e.clientX - rect.left) / rect.width) * 100);
    const y = Math.round(((e.clientY - rect.top) / rect.height) * 100);
    setSheenPos({ x, y });
  };

  const handleSimulatedNfcScan = () => {
    setIsScanningNfc(true);
    if (typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function') {
      try {
        navigator.vibrate([30, 40, 30]);
      } catch {
        // ignore
      }
    }
    setTimeout(() => {
      const rand4 = String(Math.floor(1000 + Math.random() * 8999));
      setDraftTitle('Tarjeta OPRET Escaneada');
      setDraftLast4(rand4);
      setDraftType('METRO_OPRET');
      setDraftColor('BLUE');
      setIsScanningNfc(false);
      setLinkMode('MANUAL');
    }, 1100);
  };

  const handleSubmitLinkedCard = (e: React.FormEvent) => {
    e.preventDefault();
    const created = createLinkedCard({
      title: draftTitle,
      last4: draftLast4,
      type: draftType,
      themeColor: draftColor,
      initialBalanceDOP: 100,
    });
    onAddCard(created);
    onSelectCard(created.id);
    setIsLinkOpen(false);
  };

  const previewCard = useMemo(
    () =>
      createLinkedCard({
        title: draftTitle,
        last4: draftLast4,
        type: draftType,
        themeColor: draftColor,
        initialBalanceDOP: 100,
      }),
    [draftTitle, draftLast4, draftType, draftColor]
  );

  const peekStepPx = 46;
  const frontCardHeightPx = 196;
  const stackContainerHeight =
    Math.max(0, orderedStack.length - 1) * peekStepPx + frontCardHeightPx + 4;

  return (
    <div className="flex flex-col gap-3.5 m3-tab-enter">
      {/* Selector Segmentado Material 3: Mis Tarjetas | Tarifas y 90m */}
      <div className="p-1 rounded-full bg-slate-200/80 dark:bg-[#10141E] border border-slate-300/70 dark:border-white/8 grid grid-cols-2 gap-1">
        <button
          type="button"
          onClick={() => setSubTab('CARDS')}
          data-testid="wallet-subtab-cards"
          className={`min-h-[38px] rounded-full text-xs font-extrabold flex items-center justify-center gap-1.5 m3-motion cursor-pointer ${
            subTab === 'CARDS'
              ? 'bg-[#0055A5] text-white shadow-sm'
              : 'text-slate-600 dark:text-slate-400 hover:text-slate-900 dark:hover:text-white'
          }`}
        >
          <Wallet className="w-3.5 h-3.5" />
          {lang === 'es' ? 'Mis Tarjetas' : 'My Cards'}
        </button>

        <button
          type="button"
          onClick={() => setSubTab('FARES')}
          data-testid="wallet-subtab-fares"
          className={`min-h-[38px] rounded-full text-xs font-extrabold flex items-center justify-center gap-1.5 m3-motion cursor-pointer ${
            subTab === 'FARES'
              ? 'bg-[#0055A5] text-white shadow-sm'
              : 'text-slate-600 dark:text-slate-400 hover:text-slate-900 dark:hover:text-white'
          }`}
        >
          <Timer className="w-3.5 h-3.5" />
          {lang === 'es' ? 'Tarifas y 90m' : 'Fares & 90m'}
        </button>
      </div>

      {subTab === 'FARES' ? (
        <FaresAndTimerTab
          dataset={dataset}
          timerStartedAtMs={timerStartedAtMs}
          onStartTimer={onStartTimer}
          onResetTimer={onResetTimer}
          onSpeakText={onSpeakText}
          isSpeakingTts={isSpeakingTts}
          lang={lang}
          verifiedStaleAfterDays={verifiedStaleAfterDays}
        />
      ) : (
        <div className="flex flex-col gap-3.5">
          {/* Título de Sección con Acento Degradado Obsidian */}
          <div className="flex items-end justify-between px-0.5">
            <div>
              <h2 className="text-base font-extrabold text-slate-900 dark:text-white tracking-tight">
                {lang === 'es' ? 'Billetera SIT Contactless' : 'SIT Contactless Wallet'}
              </h2>
              <div className="obsidian-heading-accent mt-1" />
            </div>
            <button
              type="button"
              onClick={() => {
                setLinkMode('NFC_SCAN');
                setIsLinkOpen(true);
              }}
              data-testid="wallet-link-card-btn"
              className="min-h-[34px] px-3 py-1 rounded-full bg-white dark:bg-[#10141E] border border-slate-200 dark:border-white/10 text-[11px] font-bold text-[#0055A5] dark:text-sky-300 flex items-center gap-1 active:scale-95 m3-motion cursor-pointer"
            >
              <Plus className="w-3.5 h-3.5" />
              {lang === 'es' ? 'Vincular tarjeta' : 'Link card'}
            </button>
          </div>

          {/* Mazo 3D Interactivo de Tarjetas (Apple / Google Wallet Fan — Cero Solapamiento) */}
          <div
            className="wallet-stack-perspective relative w-full"
            style={{ height: `${stackContainerHeight}px` }}
            data-testid="wallet-card-stack"
          >
            {orderedStack.map((card, index) => {
              const isFront = index === orderedStack.length - 1;
              const depthFromFront = orderedStack.length - 1 - index;
              const offsetY = index * peekStepPx;
              const scale = isFront ? 1 : Math.max(0.92, 1 - depthFromFront * 0.03);
              const tripsCount = Math.floor(card.balanceDOP / dataset.fareRules.metroSingle.amountDOP);

              return (
                <div
                  key={card.id}
                  role="button"
                  tabIndex={0}
                  onClick={() => onSelectCard(card.id)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' || e.key === ' ') {
                      e.preventDefault();
                      onSelectCard(card.id);
                    }
                  }}
                  onMouseMove={isFront ? handleCardPointerMove : undefined}
                  data-testid={`wallet-card-${card.id}`}
                  className="wallet-card-spring absolute inset-x-0 top-0 h-[196px] rounded-[24px] px-4 py-3.5 text-white border border-white/18 overflow-hidden cursor-pointer select-none"
                  style={{
                    zIndex: 10 + index * 10,
                    transform: `translate3d(0, ${offsetY}px, 0) scale(${scale})`,
                    transformOrigin: 'top center',
                    background: `linear-gradient(135deg, ${card.gradientFrom} 0%, ${card.gradientTo} 100%)`,
                    boxShadow: isFront
                      ? '0 -10px 28px rgba(0, 0, 0, 0.52), 0 18px 36px rgba(0, 0, 0, 0.45), inset 0 1px 0 rgba(255,255,255,0.24)'
                      : '0 -4px 16px rgba(0, 0, 0, 0.35), inset 0 1px 0 rgba(255,255,255,0.16)',
                  }}
                >
                  {/* Brillo Especular / Holográfico Dinámico */}
                  <div
                    className="pointer-events-none absolute inset-0 transition-opacity duration-300"
                    style={{
                      opacity: isFront ? 0.55 : 0.14,
                      background: `radial-gradient(circle at ${sheenPos.x}% ${sheenPos.y}%, rgba(255,255,255,0.32) 0%, transparent 56%)`,
                    }}
                  />

                  {/* Fila Superior de la Tarjeta (siempre legible incluso apilada detrás) */}
                  <div className="relative z-10 flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2 min-w-0">
                      <span className="text-[9px] font-extrabold uppercase tracking-widest px-2 py-0.5 rounded-full bg-white/16 border border-white/22 shrink-0">
                        {card.networkLabel}
                      </span>
                      {!isFront && (
                        <span className="text-xs font-extrabold truncate text-white/95">
                          {card.title}
                        </span>
                      )}
                      {isFront && card.type === 'SIT_INTEGRADA' && (
                        <span
                          className={`text-[9px] font-bold px-2 py-0.5 rounded-full shrink-0 ${
                            timerStatus.isActive
                              ? 'bg-amber-400 text-slate-950'
                              : 'bg-black/30 text-emerald-200 border border-emerald-300/30'
                          }`}
                        >
                          {timerStatus.isActive
                            ? `90m: ${timerStatus.remainingFormatted}`
                            : 'Ventana 90m'}
                        </span>
                      )}
                    </div>

                    <div className="flex items-center gap-1.5 shrink-0">
                      {!isFront && (
                        <span className="text-[11px] font-extrabold font-mono-tabular text-white/90">
                          RD${card.balanceDOP.toFixed(0)}
                        </span>
                      )}
                      <Wifi className="w-4 h-4 rotate-90 text-white/85" />
                    </div>
                  </div>

                  {/* Título y Subtítulo en Tarjeta Activa */}
                  <div className="relative z-10 mt-2.5">
                    <h3 className="text-sm font-extrabold tracking-tight truncate">
                      {card.title}
                    </h3>
                    <p className="text-[10px] text-white/75 truncate">{card.subtitle}</p>
                  </div>

                  {/* Fila Inferior: Saldo, Viajes y Serie Enmascarada */}
                  <div className="relative z-10 mt-6 flex items-end justify-between gap-2">
                    <div>
                      <div className="text-[9px] uppercase tracking-widest text-white/70">
                        {lang === 'es' ? 'Saldo actual' : 'Current balance'}
                      </div>
                      <div className="flex items-baseline gap-2 mt-0.5">
                        <span
                          className="text-2xl font-extrabold font-mono-tabular leading-none"
                          data-testid={isFront ? 'active-wallet-balance' : undefined}
                        >
                          RD${card.balanceDOP.toFixed(2)}
                        </span>
                        {card.type !== 'BANK_CONTACTLESS' && (
                          <span className="text-[11px] font-semibold text-white/80">
                            · {tripsCount} viajes
                          </span>
                        )}
                      </div>
                    </div>

                    <div className="text-right shrink-0">
                      <div className="w-8 h-5 rounded-md bg-gradient-to-br from-amber-200/80 to-amber-500/70 border border-white/30 ml-auto mb-1" />
                      <span className="text-[11px] font-mono-tabular text-white/85">
                        {card.maskedSerial}
                      </span>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>

          {/* Botones de Acción Principal de la Tarjeta Activa */}
          {selectedCard && (
            <div className="grid grid-cols-2 gap-2.5">
              <button
                type="button"
                onClick={onOpenNfcModal}
                data-testid="wallet-pay-nfc-btn"
                className="min-h-[46px] px-4 py-2.5 rounded-2xl bg-gradient-to-r from-[#0055A5] to-[#16A34A] text-white text-xs font-extrabold flex items-center justify-center gap-2 shadow-lg shadow-sky-950/50 active:scale-95 m3-motion cursor-pointer"
              >
                <Nfc className="w-4 h-4" />
                {lang === 'es' ? 'Pagar con NFC' : 'Pay with NFC'}
              </button>

              <button
                type="button"
                onClick={() => {
                  setLastReceipt(null);
                  setIsTopUpOpen(true);
                }}
                data-testid="wallet-topup-btn"
                className="min-h-[46px] px-4 py-2.5 rounded-2xl bg-white dark:bg-[#10141E] border border-slate-200 dark:border-white/10 text-slate-900 dark:text-white text-xs font-extrabold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
              >
                <CreditCard className="w-4 h-4 text-sky-400" />
                {lang === 'es' ? 'Recarga rápida' : 'Quick top-up'}
              </button>
            </div>
          )}

          {/* Monitor en Vivo de "Último Tren" y Horario Santo Domingo (AST) */}
          <div
            className="rounded-[24px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-3.5 flex flex-col gap-2.5"
            data-testid="last-train-monitor"
          >
            <div className="flex items-center justify-between gap-2">
              <span className="text-[11px] font-extrabold text-slate-900 dark:text-white flex items-center gap-1.5">
                <Clock className="w-3.5 h-3.5 text-sky-400" />
                {lang === 'es' ? 'Monitor de Último Tren (AST)' : 'Last Train Monitor (AST)'}
              </span>
              <span className="text-[10px] font-mono-tabular px-2 py-0.5 rounded-full bg-sky-500/15 text-sky-600 dark:text-sky-300 font-bold">
                SD {serviceStatus.astTimeFormatted}
              </span>
            </div>

            <div className="grid grid-cols-2 gap-2">
              <div className="rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 p-2.5">
                <div className="flex items-center justify-between text-[10px] font-bold">
                  <span className="text-[#0055A5] dark:text-sky-400">Metro L1/L2</span>
                  <span
                    className={
                      serviceStatus.metroOpen
                        ? 'text-emerald-500'
                        : 'text-rose-400'
                    }
                  >
                    {serviceStatus.metroOpen ? 'En servicio' : 'Cerrado'}
                  </span>
                </div>
                <div className="text-xs font-extrabold text-slate-900 dark:text-white font-mono-tabular mt-1">
                  {serviceStatus.metroRemainingText}
                </div>
                <div className="text-[10px] text-slate-500 dark:text-slate-400 mt-0.5">
                  Cierre: {serviceStatus.metroClosingLabel}
                </div>
              </div>

              <div className="rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 p-2.5">
                <div className="flex items-center justify-between text-[10px] font-bold">
                  <span className="text-rose-500 dark:text-rose-400">Teleférico T1/T2</span>
                  <span
                    className={
                      serviceStatus.telefericoOpen
                        ? 'text-emerald-500'
                        : 'text-rose-400'
                    }
                  >
                    {serviceStatus.telefericoOpen ? 'En servicio' : 'Cerrado'}
                  </span>
                </div>
                <div className="text-xs font-extrabold text-slate-900 dark:text-white font-mono-tabular mt-1">
                  {serviceStatus.telefericoRemainingText}
                </div>
                <div className="text-[10px] text-slate-500 dark:text-slate-400 mt-0.5">
                  Cierre: {serviceStatus.telefericoClosingLabel}
                </div>
              </div>
            </div>

            <div className="rounded-xl bg-amber-500/10 border border-amber-500/20 px-2.5 py-2 flex items-start gap-2 text-[10px] text-amber-800 dark:text-amber-200 leading-snug">
              <CloudLightning className="w-3.5 h-3.5 text-amber-500 shrink-0 mt-0.5" />
              <span>
                {lang === 'es'
                  ? serviceStatus.telefericoWeatherNoticeEs
                  : serviceStatus.telefericoWeatherNoticeEn}
              </span>
            </div>
          </div>

          {/* Historial de Actividad de la Billetera */}
          <div className="rounded-[24px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-3.5 flex flex-col gap-2.5">
            <div className="flex items-center justify-between">
              <h3 className="text-xs font-extrabold text-slate-900 dark:text-white flex items-center gap-1.5">
                <ReceiptText className="w-3.5 h-3.5 text-sky-400" />
                {lang === 'es' ? 'Historial de Actividad' : 'Activity History'}
              </h3>
              <span className="text-[10px] font-mono-tabular text-slate-500">
                {activity.length} mov.
              </span>
            </div>

            <div className="flex flex-col gap-2" data-testid="wallet-activity-list">
              {activity.slice(0, 8).map((item) => {
                const isCredit = item.amountDOP > 0;
                return (
                  <div
                    key={item.id}
                    className="rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/6 px-3 py-2.5 flex items-center justify-between gap-2.5"
                  >
                    <div className="flex items-center gap-2.5 min-w-0">
                      <span
                        className={`w-8 h-8 rounded-full flex items-center justify-center shrink-0 ${
                          isCredit
                            ? 'bg-emerald-500/15 text-emerald-500'
                            : item.kind === 'TRANSFER_FREE'
                            ? 'bg-sky-500/15 text-sky-400'
                            : 'bg-slate-200 dark:bg-white/10 text-slate-700 dark:text-slate-200'
                        }`}
                      >
                        {isCredit ? (
                          <ArrowDownLeft className="w-4 h-4" />
                        ) : (
                          <ArrowUpRight className="w-4 h-4" />
                        )}
                      </span>
                      <div className="min-w-0">
                        <div className="text-xs font-bold text-slate-900 dark:text-white truncate">
                          {item.title}
                        </div>
                        <div className="text-[10px] text-slate-500 dark:text-slate-400 truncate">
                          {item.subtitle} · {item.timestampLabel}
                        </div>
                      </div>
                    </div>

                    <span
                      className={`text-xs font-extrabold font-mono-tabular shrink-0 ${
                        isCredit
                          ? 'text-emerald-500'
                          : item.amountDOP === 0
                          ? 'text-sky-400'
                          : 'text-slate-900 dark:text-white'
                      }`}
                    >
                      {isCredit
                        ? `+RD$${item.amountDOP}`
                        : item.amountDOP === 0
                        ? 'RD$0'
                        : `-RD$${Math.abs(item.amountDOP)}`}
                    </span>
                  </div>
                );
              })}
            </div>
          </div>
        </div>
      )}

      {/* Sheet Modal: Recarga Rápida Simulada */}
      {isTopUpOpen && selectedCard && (
        <div
          className="absolute inset-0 z-[960] bg-black/75 backdrop-blur-md flex items-end justify-center"
          onClick={() => setIsTopUpOpen(false)}
        >
          <div
            className="w-full rounded-t-[28px] bg-white dark:bg-[#10141E] border-t border-slate-200 dark:border-white/10 p-5 pb-8 shadow-2xl m3-sheet-enter"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="w-10 h-1 rounded-full bg-slate-300 dark:bg-white/25 mx-auto mb-3.5" />
            <div className="flex items-center justify-between mb-3">
              <div>
                <h3 className="text-sm font-extrabold text-slate-900 dark:text-white">
                  {lang === 'es' ? 'Recarga Rápida Simulada' : 'Simulated Quick Top-Up'}
                </h3>
                <p className="text-[11px] text-slate-500 dark:text-slate-400">
                  {selectedCard.title} · Saldo RD${selectedCard.balanceDOP.toFixed(2)}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setIsTopUpOpen(false)}
                aria-label="Cerrar recarga"
                className="w-8 h-8 rounded-full bg-slate-100 dark:bg-white/10 text-slate-700 dark:text-slate-200 flex items-center justify-center cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {lastReceipt && (
              <div className="mb-3 p-3 rounded-2xl bg-emerald-500/15 border border-emerald-500/35 text-emerald-700 dark:text-emerald-300 text-xs font-bold flex items-center gap-2">
                <CheckCircle2 className="w-4 h-4 shrink-0" />
                <span>{lastReceipt}</span>
              </div>
            )}

            <div className="grid grid-cols-2 gap-2.5">
              {WALLET_TOPUP_OPTIONS.map((opt) => (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => {
                    onTopUpCard(selectedCard.id, opt);
                    setLastReceipt(
                      `Recibo #SD-${String(Date.now()).slice(-4)}: +RD$${opt.creditedDOP}.00 acreditados al instante.`
                    );
                  }}
                  data-testid={`topup-opt-${opt.id}`}
                  className="p-3.5 rounded-2xl bg-slate-50 dark:bg-[#171C28] hover:border-sky-400/60 border border-slate-200/80 dark:border-white/10 text-left active:scale-95 m3-motion cursor-pointer"
                >
                  <div className="text-sm font-extrabold font-mono-tabular text-slate-900 dark:text-white">
                    {opt.label}
                  </div>
                  <div className="text-[10px] font-bold text-emerald-600 dark:text-emerald-400 mt-1">
                    {opt.badge}
                  </div>
                </button>
              ))}
            </div>
          </div>
        </div>
      )}

      {/* Sheet Modal: + Vincular Tarjeta (Escaneo NFC Simulado + Ingreso Manual con Vista 3D en Vivo) */}
      {isLinkOpen && (
        <div
          className="absolute inset-0 z-[960] bg-black/75 backdrop-blur-md flex items-end justify-center"
          onClick={() => setIsLinkOpen(false)}
        >
          <div
            className="w-full max-h-[88%] overflow-y-auto rounded-t-[28px] bg-white dark:bg-[#10141E] border-t border-slate-200 dark:border-white/10 p-5 pb-8 shadow-2xl m3-sheet-enter"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="w-10 h-1 rounded-full bg-slate-300 dark:bg-white/25 mx-auto mb-3.5" />
            <div className="flex items-center justify-between mb-3">
              <h3 className="text-sm font-extrabold text-slate-900 dark:text-white">
                {lang === 'es' ? 'Vincular nueva tarjeta' : 'Link new card'}
              </h3>
              <button
                type="button"
                onClick={() => setIsLinkOpen(false)}
                aria-label="Cerrar vincular tarjeta"
                className="w-8 h-8 rounded-full bg-slate-100 dark:bg-white/10 text-slate-700 dark:text-slate-200 flex items-center justify-center cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {/* Selector Escaneo NFC vs Manual */}
            <div className="grid grid-cols-2 gap-1.5 p-1 rounded-full bg-slate-100 dark:bg-[#171C28] mb-4">
              <button
                type="button"
                onClick={() => setLinkMode('NFC_SCAN')}
                className={`min-h-[34px] rounded-full text-[11px] font-bold cursor-pointer m3-motion ${
                  linkMode === 'NFC_SCAN'
                    ? 'bg-[#0055A5] text-white'
                    : 'text-slate-600 dark:text-slate-400'
                }`}
              >
                Escaneo NFC
              </button>
              <button
                type="button"
                onClick={() => setLinkMode('MANUAL')}
                className={`min-h-[34px] rounded-full text-[11px] font-bold cursor-pointer m3-motion ${
                  linkMode === 'MANUAL'
                    ? 'bg-[#0055A5] text-white'
                    : 'text-slate-600 dark:text-slate-400'
                }`}
              >
                Ingreso manual
              </button>
            </div>

            {linkMode === 'NFC_SCAN' ? (
              <div className="flex flex-col items-center text-center gap-4 py-4">
                <div className="relative w-24 h-24 rounded-full flex items-center justify-center">
                  <span className="absolute inset-0 rounded-full border-2 border-sky-400/50 nfc-ripple-1" />
                  <span className="absolute inset-0 rounded-full border-2 border-emerald-400/40 nfc-ripple-2" />
                  <div className="relative z-10 w-16 h-16 rounded-full bg-[#171C28] border border-sky-400/50 text-sky-300 flex items-center justify-center">
                    <Nfc className="w-7 h-7" />
                  </div>
                </div>
                <p className="text-xs text-slate-600 dark:text-slate-300 max-w-[260px]">
                  {isScanningNfc
                    ? 'Leyendo chip contactless OPRET/SIT...'
                    : 'Acerca tu tarjeta Metro SDGO o bancaria a la parte trasera del teléfono.'}
                </p>
                <button
                  type="button"
                  onClick={handleSimulatedNfcScan}
                  disabled={isScanningNfc}
                  className="w-full min-h-[44px] rounded-2xl bg-gradient-to-r from-[#0055A5] to-[#16A34A] text-white text-xs font-extrabold flex items-center justify-center gap-2 active:scale-95 m3-motion cursor-pointer"
                >
                  <Sparkles className="w-4 h-4" />
                  {isScanningNfc ? 'Detectando chip...' : 'Simular lectura de chip NFC'}
                </button>
              </div>
            ) : (
              <form onSubmit={handleSubmitLinkedCard} className="flex flex-col gap-3">
                {/* Vista Previa 3D en Tiempo Real */}
                <div
                  className="rounded-[20px] p-4 text-white border border-white/15 shadow-lg"
                  style={{
                    background: `linear-gradient(135deg, ${previewCard.gradientFrom} 0%, ${previewCard.gradientTo} 100%)`,
                  }}
                >
                  <div className="flex items-center justify-between">
                    <span className="text-[10px] font-extrabold uppercase tracking-wider px-2 py-0.5 rounded-full bg-white/15">
                      {previewCard.networkLabel}
                    </span>
                    <Wifi className="w-4 h-4 rotate-90 text-white/80" />
                  </div>
                  <div className="text-sm font-extrabold mt-2 truncate">
                    {previewCard.title}
                  </div>
                  <div className="flex items-end justify-between mt-4">
                    <span className="text-lg font-extrabold font-mono-tabular">
                      RD$100.00
                    </span>
                    <span className="text-xs font-mono-tabular text-white/80">
                      {previewCard.maskedSerial}
                    </span>
                  </div>
                </div>

                <div className="grid grid-cols-3 gap-2">
                  <div className="col-span-2">
                    <label className="text-[10px] font-bold text-slate-400 uppercase block mb-1">
                      Nombre de tarjeta
                    </label>
                    <input
                      type="text"
                      value={draftTitle}
                      onChange={(e) => setDraftTitle(e.target.value)}
                      required
                      className="w-full min-h-[40px] px-3 rounded-xl bg-slate-100 dark:bg-[#171C28] border border-slate-200 dark:border-white/10 text-xs text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-sky-500"
                    />
                  </div>
                  <div>
                    <label className="text-[10px] font-bold text-slate-400 uppercase block mb-1">
                      Últimos 4
                    </label>
                    <input
                      type="text"
                      maxLength={4}
                      value={draftLast4}
                      onChange={(e) => setDraftLast4(e.target.value.replace(/\D/g, ''))}
                      required
                      className="w-full min-h-[40px] px-3 rounded-xl bg-slate-100 dark:bg-[#171C28] border border-slate-200 dark:border-white/10 text-xs font-mono-tabular text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-sky-500"
                    />
                  </div>
                </div>

                <div className="grid grid-cols-3 gap-1.5">
                  {(
                    [
                      { id: 'METRO_OPRET', label: 'Metro OPRET' },
                      { id: 'SIT_INTEGRADA', label: 'SIT 90m' },
                      { id: 'BANK_CONTACTLESS', label: 'Bancaria' },
                    ] as const
                  ).map((t) => (
                    <button
                      key={t.id}
                      type="button"
                      onClick={() => setDraftType(t.id)}
                      className={`py-2 rounded-xl text-[11px] font-bold border cursor-pointer ${
                        draftType === t.id
                          ? 'bg-[#0055A5] border-sky-400 text-white'
                          : 'bg-slate-100 dark:bg-[#171C28] border-transparent text-slate-600 dark:text-slate-300'
                      }`}
                    >
                      {t.label}
                    </button>
                  ))}
                </div>

                <div className="flex items-center justify-between gap-2">
                  <span className="text-[11px] font-bold text-slate-500 dark:text-slate-400">
                    Color de tarjeta:
                  </span>
                  <div className="flex items-center gap-2">
                    {(
                      [
                        { id: 'BLUE', hex: '#0055A5' },
                        { id: 'EMERALD', hex: '#0D9488' },
                        { id: 'OBSIDIAN', hex: '#272C3D' },
                        { id: 'CRIMSON', hex: '#B91C1C' },
                      ] as const
                    ).map((c) => (
                      <button
                        key={c.id}
                        type="button"
                        onClick={() => setDraftColor(c.id)}
                        aria-label={`Color ${c.id}`}
                        className={`w-7 h-7 rounded-full border-2 cursor-pointer ${
                          draftColor === c.id ? 'border-white scale-110' : 'border-transparent opacity-75'
                        }`}
                        style={{ backgroundColor: c.hex }}
                      />
                    ))}
                  </div>
                </div>

                <button
                  type="submit"
                  className="w-full min-h-[44px] mt-1 rounded-2xl bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-extrabold active:scale-95 m3-motion cursor-pointer"
                >
                  Guardar en Billetera SIT
                </button>
              </form>
            )}
          </div>
        </div>
      )}
    </div>
  );
};
