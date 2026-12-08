import { Routes } from '@angular/router';

/** Rutas del módulo "Soporte" del portal del cliente (se montan en /portal/support). */
export const SUPPORT_ROUTES: Routes = [
  {
    path: '',
    loadComponent: () => import('./support.page').then((m) => m.SoportePage),
  },
  {
    // Conversación de una solicitud.
    path: 'ticket/:id',
    loadComponent: () => import('./support-ticket.page').then((m) => m.SoporteTicketPage),
  },
];
