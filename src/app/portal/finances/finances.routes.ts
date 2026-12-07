import { Routes } from '@angular/router';

/** Rutas del módulo "Finanzas" del portal del cliente (se montan en /portal/finances). */
export const FINANCES_ROUTES: Routes = [
  {
    path: '',
    loadComponent: () => import('./finances.page').then((m) => m.FinanzasPage),
  },
  {
    // Detalle de un envío de estados de cuenta.
    path: ':batchId',
    loadComponent: () => import('./finance-batch.page').then((m) => m.FinanceBatchPage),
  },
];
