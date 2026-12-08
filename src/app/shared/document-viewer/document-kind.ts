export type DocumentKind = 'pdf' | 'image' | 'word' | 'sheet' | 'text' | 'video' | 'audio' | 'other';

const KINDS: [DocumentKind, RegExp, RegExp][] = [
  ['pdf', /^pdf$/, /^application\/pdf$/],
  // HEIC y TIFF quedan fuera: el WebView de Android no los pinta
  ['image', /^(jpe?g|png|gif|bmp|webp|svg)$/, /^image\/(jpeg|png|gif|bmp|webp|svg\+xml)$/],
  ['word', /^docx$/, /^application\/vnd\.openxmlformats-officedocument\.wordprocessingml\.document$/],
  ['sheet', /^xlsx$/, /^application\/vnd\.openxmlformats-officedocument\.spreadsheetml\.sheet$/],
  ['text', /^(txt|csv|log|md|json|xml)$/, /^text\/(plain|csv)$/],
  ['video', /^(mp4|m4v|webm|mov)$/, /^video\/(mp4|webm|quicktime)$/],
  ['audio', /^(mp3|m4a|aac|ogg|oga|opus|wav)$/, /^audio\//],
];

/** Cómo se muestra un archivo: manda la extensión; si no la conocemos, el tipo que dio el servidor. */
export function documentKind(name: string, contentType?: string | null): DocumentKind {
  const extension = /\.([a-z0-9]{1,5})$/i.exec(name.trim())?.[1].toLowerCase();
  const type = (contentType ?? '').split(';')[0].trim().toLowerCase();
  const match = extension ? KINDS.find(([, byName]) => byName.test(extension)) : undefined;
  return (match ?? KINDS.find(([, , byType]) => byType.test(type)))?.[0] ?? 'other';
}
