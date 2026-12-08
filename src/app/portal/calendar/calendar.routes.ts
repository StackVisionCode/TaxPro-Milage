import { Routes } from '@angular/router';

/** Rutas del módulo "Calendario" del portal del cliente (se montan en /portal/calendar). */
export const CALENDAR_ROUTES: Routes = [
  {
    path: '',
    loadComponent: () => import('./calendar.page').then((m) => m.CalendarioPage),
  },
  {
    // Reserva en línea: tipo → preparador → día y hora → confirmar.
    path: 'book',
    loadComponent: () => import('./booking.page').then((m) => m.ReservarCitaPage),
  },
];
