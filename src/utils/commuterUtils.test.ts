import test from 'node:test';
import assert from 'node:assert/strict';
import {
  applyWalletTopUp,
  buildWhatsAppArrivalMessage,
  createLinkedCard,
  estimateStationCrowdLevel,
  getSantoDomingoServiceStatus,
  INITIAL_WALLET_CARDS,
  parseChatMarkdown,
  processNfcTap,
  WALLET_TOPUP_OPTIONS,
} from './commuterUtils';
import { OFFICIAL_TRANSIT_DATASET } from '../data/officialTransitData';

test('getSantoDomingoServiceStatus reports open Metro & Teleférico during weekday afternoon AST', () => {
  // 2026-11-18 18:00 UTC = 14:00 AST (Wednesday)
  const wedAfternoon = new Date('2026-11-18T18:00:00Z');
  const status = getSantoDomingoServiceStatus(wedAfternoon, 'es');
  assert.equal(status.dayType, 'WEEKDAY');
  assert.equal(status.metroOpen, true);
  assert.equal(status.telefericoOpen, true);
  assert.equal(status.metroClosingLabel, '10:30 PM');
  assert.equal(status.telefericoClosingLabel, '9:00 PM');
});

test('processNfcTap deducts RD$35 SIT fare and triggers 90-minute timer', () => {
  const result = processNfcTap(
    INITIAL_WALLET_CARDS,
    'card_sit_bono',
    'SIT_35',
    'Los Alcarrizos'
  );
  assert.equal(result.success, true);
  assert.equal(result.chargedDOP, 35);
  assert.equal(result.shouldStart90MinTimer, true);
  const updatedCard = result.updatedCards.find((c) => c.id === 'card_sit_bono');
  assert.equal(updatedCard?.balanceDOP, 140);
  assert.equal(result.activity?.amountDOP, -35);
});

test('processNfcTap supports RD$0 free transfer and rejects insufficient balance', () => {
  const freeTap = processNfcTap(
    INITIAL_WALLET_CARDS,
    'card_metro_opret',
    'FREE_TRANSFER_0',
    'Juan Pablo Duarte'
  );
  assert.equal(freeTap.success, true);
  assert.equal(freeTap.chargedDOP, 0);
  assert.equal(freeTap.shouldStart90MinTimer, false);

  const metroTap = processNfcTap(INITIAL_WALLET_CARDS, 'card_metro_opret', 'METRO_20');
  assert.equal(metroTap.success, true);
  assert.equal(metroTap.chargedDOP, 20);

  const emptyCards = INITIAL_WALLET_CARDS.map((c) => ({ ...c, balanceDOP: 10 }));
  const failedTap = processNfcTap(emptyCards, 'card_metro_opret', 'METRO_20');
  assert.equal(failedTap.success, false);
  assert.ok(failedTap.errorEs?.includes('Saldo insuficiente'));
});

test('applyWalletTopUp credits Multi 10 bonus and createLinkedCard formats serial', () => {
  const multi10 = WALLET_TOPUP_OPTIONS.find((o) => o.id === 'MULTI_10')!;
  const topped = applyWalletTopUp(INITIAL_WALLET_CARDS, 'card_metro_opret', multi10);
  const card = topped.updatedCards.find((c) => c.id === 'card_metro_opret');
  assert.equal(card?.balanceDOP, 340); // 140 + 200 credited (Multi 10 OPRET: paga RD$185, recibe 10 viajes de RD$20)
  assert.equal(topped.activity?.amountDOP, 200);

  const custom = createLinkedCard({
    title: 'Tarjeta Universitaria',
    last4: '5512',
    type: 'SIT_INTEGRADA',
    themeColor: 'EMERALD',
  });
  assert.equal(custom.maskedSerial, '•••• 5512');
  assert.equal(custom.networkLabel, 'SIT RD');
});

test('parseChatMarkdown parses bold and deduplicates links cleanly without raw asterisks', () => {
  const parsed = parseChatMarkdown(
    'Usa **Juan Pablo Duarte** para transbordo gratis.\nVer [OPRET Oficial](https://opret.gob.do) y https://opret.gob.do'
  );
  assert.equal(parsed.length, 2);
  assert.equal(parsed[0].tokens.some((t) => t.type === 'bold' && t.value === 'Juan Pablo Duarte'), true);
  const links = parsed[1].tokens.filter((t) => t.type === 'link');
  assert.equal(links.length, 1);
  assert.equal(links[0].type === 'link' ? links[0].label : '', 'OPRET Oficial');
});

test('estimateStationCrowdLevel and buildWhatsAppArrivalMessage work deterministically', () => {
  const duarte = OFFICIAL_TRANSIT_DATASET.stations.find(
    (s) => s.id === 'L1_JUAN_PABLO_DUARTE'
  )!;
  // 2026-11-18 22:00 UTC = 18:00 AST (Wednesday rush hour)
  const peakInfo = estimateStationCrowdLevel(duarte, new Date('2026-11-18T22:00:00Z'));
  assert.equal(peakInfo.level, 'HORA_PICO');

  const wa = buildWhatsAppArrivalMessage(duarte, null, 'es');
  assert.ok(wa.url.startsWith('https://wa.me/?text='));
  assert.ok(wa.text.includes('Juan Pablo Duarte'));
});
