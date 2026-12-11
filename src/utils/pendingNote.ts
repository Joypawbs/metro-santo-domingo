/**
 * @file pendingNote.ts
 * @description Muestra "Por verificar" en lugar de la marca cruda TODO_VERIFICAR (como PendingNote
 * en iOS). Solo cambia cómo se ve el texto; los datos no cambian.
 */

export const PENDING_TOKEN = 'TODO_VERIFICAR';

export interface PendingNoteParts {
  text: string;
  /** null = el texto no tenía marca; '' = marca sin detalle */
  pending: string | null;
}

function removeFirst(re: RegExp, s: string): { group: string; removed: string } | null {
  const m = re.exec(s);
  if (!m) return null;
  return { group: m[1] ?? '', removed: s.slice(0, m.index) + s.slice(m.index + m[0].length) };
}

export function splitPendingNote(raw: string): PendingNoteParts {
  if (!raw.includes(PENDING_TOKEN)) return { text: raw, pending: null };
  let text = raw;
  let pending = '';
  const paren = removeFirst(/\s*\(TODO_VERIFICAR:?\s*([^)]*)\)/, text);
  const dash = paren ? null : removeFirst(/\s*[—–-]\s*TODO_VERIFICAR\b/, text);
  const lead = paren || dash ? null : removeFirst(/TODO_VERIFICAR:?\s*(.*)$/, text);
  if (paren) {
    pending = paren.group;
    text = paren.removed;
  } else if (dash) {
    text = dash.removed;
  } else if (lead) {
    pending = lead.group;
    text = lead.removed;
  }
  text = text
    .replace(/\s+([.,;])/g, '$1')
    .replace(/\s{2,}/g, ' ')
    .replace(/\.{2,}/g, '.')
    .trim();
  if (text === '.') text = '';
  return { text, pending: pending.trim() };
}

/** Para textos largos (respuesta del motor local): la marca se lee como "por verificar" */
export function humanizePending(s: string, lang: 'es' | 'en'): string {
  return s
    .split(`\`${PENDING_TOKEN}\``)
    .join(PENDING_TOKEN)
    .split(PENDING_TOKEN)
    .join(lang === 'es' ? 'por verificar' : 'to verify');
}

/** Texto de una línea para mostrar: "texto · Por verificar: detalle" */
export function pendingNoteLine(raw: string, lang: 'es' | 'en'): string {
  const n = splitPendingNote(raw);
  if (n.pending === null) return n.text;
  const label = lang === 'es' ? 'Por verificar' : 'To verify';
  const mark = n.pending ? `${label}: ${n.pending}` : label;
  return n.text ? `${n.text} · ${mark}` : mark;
}
