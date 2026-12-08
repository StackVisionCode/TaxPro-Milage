import { documentKind } from './document-kind';

describe('documentKind', () => {
  it('reconoce por la extensión lo que la app sabe mostrar', () => {
    expect(documentKind('W-2 2025.PDF')).toBe('pdf');
    expect(documentKind('carta.docx')).toBe('word');
    expect(documentKind('gastos.xlsx')).toBe('sheet');
    expect(documentKind('foto.jpeg')).toBe('image');
    expect(documentKind('gastos.csv')).toBe('text');
  });

  it('sin extensión usa el tipo del servidor', () => {
    expect(documentKind('Archivo adjunto', 'application/pdf; charset=binary')).toBe('pdf');
  });

  it('lo que no se puede mostrar queda como otro', () => {
    expect(documentKind('IMG_1.heic', 'image/heic')).toBe('other');
    expect(documentKind('viejo.doc', 'application/msword')).toBe('other');
    expect(documentKind('todo.zip')).toBe('other');
  });
});
