import {
  APP_MESSAGES,
  appLanguage,
  formatAppDate,
  resolveAppLanguage,
  setAppLanguage,
  t,
  tCount,
} from './app-messages';

const placeholders = (text: string) => (text.match(/\{\{\s*\w+\s*\}\}/g) ?? []).map((p) => p.replace(/\s/g, '')).sort();

describe('AppMessages', () => {
  afterEach(() => setAppLanguage('en'));

  it('has the same keys in English and Spanish, none empty', () => {
    expect(Object.keys(APP_MESSAGES.es).sort()).toEqual(Object.keys(APP_MESSAGES.en).sort());
    for (const language of ['en', 'es'] as const)
      for (const [key, text] of Object.entries(APP_MESSAGES[language]))
        expect(text.trim()).withContext(`${language}.${key}`).not.toBe('');
  });

  it('keeps the same placeholders in both languages', () => {
    for (const [key, text] of Object.entries(APP_MESSAGES.en))
      expect(placeholders(APP_MESSAGES.es[key as keyof typeof APP_MESSAGES.es]))
        .withContext(key)
        .toEqual(placeholders(text));
  });

  it('switches the language at runtime', () => {
    setAppLanguage('en');
    expect(t('sync.export')).toBe('Export trips');
    setAppLanguage('es');
    expect(appLanguage()).toBe('es');
    expect(t('sync.export')).toBe('Exportar viajes');
  });

  it('fills in the parameters', () => {
    setAppLanguage('en');
    expect(t('access.graceShort', { date: 'Dec 30, 2026' })).toBe('Mobile app access ends on Dec 30, 2026');
  });

  it('picks the singular or the plural', () => {
    setAppLanguage('en');
    expect(tCount('sync.pending', 1)).toBe("1 trip is saved on this phone and hasn't synced.");
    expect(tCount('sync.pending', 3)).toBe("3 trips are saved on this phone and haven't synced.");
    setAppLanguage('es');
    expect(tCount('sync.pending', 2)).toBe('2 viajes están guardados en este teléfono y no se han sincronizado.');
  });

  it('uses the profile language first, then the device, then English', () => {
    expect(resolveAppLanguage('es', 'en-US')).toBe('es');
    expect(resolveAppLanguage(null, 'es-MX')).toBe('es');
    expect(resolveAppLanguage(undefined, 'fr-FR')).toBe('en');
    expect(resolveAppLanguage('pt', null)).toBe('en');
  });

  it('formats dates in the active language', () => {
    setAppLanguage('en');
    expect(formatAppDate('2026-12-30T10:00:00Z')).toBe('December 30, 2026');
    setAppLanguage('es');
    expect(formatAppDate('2026-12-30T10:00:00Z')).toContain('diciembre');
  });
});
