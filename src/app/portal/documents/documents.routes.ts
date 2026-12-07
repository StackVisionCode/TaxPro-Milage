import { Routes } from '@angular/router';

/**
 * Rutas del módulo "Documentos" del portal del cliente (se montan en /portal/documents).
 *  - ``                bóveda: años fiscales, colecciones, recientes (`?send=1&request=<id>` abre "Enviar documentos")
 *  - `list`            archivos de una colección y un año (`?c=<colección>&y=<todos|sin|año>&q=1` enfoca la búsqueda)
 *  - `folders`         carpetas de la raíz
 *  - `folder/:id`      una carpeta abierta
 *  - `file/:id`        detalle de un archivo
 */
export const DOCUMENTS_ROUTES: Routes = [
  {
    path: '',
    pathMatch: 'full',
    loadComponent: () => import('./documents.page').then((m) => m.DocumentosPage),
  },
  {
    path: 'list',
    data: { modo: 'coleccion' },
    loadComponent: () => import('./documents-list.page').then((m) => m.DocumentosListaPage),
  },
  {
    path: 'folders',
    data: { modo: 'carpetas' },
    loadComponent: () => import('./documents-list.page').then((m) => m.DocumentosListaPage),
  },
  {
    path: 'folder/:id',
    data: { modo: 'carpeta' },
    loadComponent: () => import('./documents-list.page').then((m) => m.DocumentosListaPage),
  },
  {
    path: 'file/:id',
    loadComponent: () => import('./document-detail.page').then((m) => m.DocumentoDetallePage),
  },
];
