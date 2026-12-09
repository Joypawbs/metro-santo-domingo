/**
 * @file brandTokens.ts
 * @description Tokens centralizados de diseño, identidad visual institucional,
 * logotipos, tipografía y paleta cromática para el Metro y Teleférico de Santo Domingo.
 *
 * NOTA INSTITUCIONAL (NORTIC / OPRET / FITRAM):
 * Los logotipos adjuntos por el usuario se referencian en un único punto para
 * permitir su reemplazo inmediato por activos SVG oficiales cuando se emita
 * la autorización escrita de uso institucional.
 */

export interface BrandConfig {
  isOfficialAuthorizedBuild: boolean;
  disclaimerEs: string;
  disclaimerEn: string;
  metroLogoPath: string;
  telefericoLogoPath: string;
  requestOfficialAssetsNoticeEs: string;
  requestOfficialAssetsNoticeEn: string;
  colors: {
    metroPrimaryBlue: string;
    metroPrimaryGreen: string;
    telefericoPrimaryRed: string;
    telefericoPrimaryBlue: string;
    sitIntegratedAmber: string;
    lines: Record<string, { primary: string; badgeBg: string; text: string }>;
  };
  typography: {
    displayFont: string;
    bodyFont: string;
    monoFont: string;
    officialFallbackNote: string;
  };
}

export const BRAND_TOKENS: BrandConfig = {
  isOfficialAuthorizedBuild: false,
  disclaimerEs:
    'Demo Técnica Independiente para Evaluación Institucional (OPRET / FITRAM / OPTIC). No representa una publicación oficial hasta contar con autorización escrita.',
  disclaimerEn:
    'Independent Technical Demo for Institutional Evaluation (OPRET / FITRAM / OPTIC). Not an official release until written authorization is granted.',
  // Archivo único para reemplazo de logos oficiales (SVG/PNG)
  metroLogoPath: '/assets/aistudio/images_e8503092.jpg',
  telefericoLogoPath: '/assets/aistudio/teleferico_2f7b8464.jpg',
  requestOfficialAssetsNoticeEs:
    'TODO_VERIFICAR_ACTIVOS: Pendiente entrega de Manual de Marca Oficial OPRET/FITRAM, logotipos vectoriales (.SVG) y fuentes licenciadas para producción.',
  requestOfficialAssetsNoticeEn:
    'TODO_VERIFICAR_ACTIVOS: Pending delivery of Official OPRET/FITRAM Brand Manual, vector logos (.SVG), and licensed fonts for production.',
  colors: {
    metroPrimaryBlue: '#0055A5',
    metroPrimaryGreen: '#1E9E5A',
    telefericoPrimaryRed: '#D91E2A',
    telefericoPrimaryBlue: '#1A3B8B',
    sitIntegratedAmber: '#D97706',
    lines: {
      L1: {
        primary: '#0055A5',
        badgeBg: 'rgba(0, 85, 165, 0.15)',
        text: '#38BDF8',
      },
      L2: {
        primary: '#16A34A',
        badgeBg: 'rgba(22, 163, 74, 0.15)',
        text: '#4ADE80',
      },
      L2C: {
        primary: '#F59E0B',
        badgeBg: 'rgba(245, 158, 11, 0.15)',
        text: '#FBBF24',
      },
      T1: {
        primary: '#DC2626',
        badgeBg: 'rgba(220, 38, 38, 0.15)',
        text: '#F87171',
      },
      T2: {
        primary: '#7C3AED',
        badgeBg: 'rgba(124, 58, 237, 0.15)',
        text: '#A78BFA',
      },
      T3: {
        primary: '#0D9488',
        badgeBg: 'rgba(13, 148, 136, 0.15)',
        text: '#2DD4BF',
      },
    },
  },
  typography: {
    displayFont: 'Plus Jakarta Sans',
    bodyFont: 'DM Sans',
    monoFont: 'JetBrains Mono',
    officialFallbackNote:
      'Tipografía open-source geométrica (Plus Jakarta Sans + DM Sans + JetBrains Mono) documentada como fallback gratuito compatible con normas NORTIC A2 hasta recibir fuentes del manual oficial.',
  },
};
