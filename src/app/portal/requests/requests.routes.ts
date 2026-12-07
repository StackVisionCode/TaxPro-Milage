import { Routes } from '@angular/router';

/**
 * Rutas del módulo "Solicitudes" del portal del cliente (se montan en /portal/requests):
 * la bandeja, el asistente de un formulario y el detalle de una solicitud de documento.
 */
export const REQUESTS_ROUTES: Routes = [
  {
    path: '',
    loadComponent: () => import('./requests.page').then((m) => m.SolicitudesPage),
  },
  {
    path: 'forms/:id',
    loadComponent: () => import('./form-fill.page').then((m) => m.FormFillPage),
  },
  {
    path: ':id',
    loadComponent: () => import('./request-detail.page').then((m) => m.RequestDetailPage),
  },
];
