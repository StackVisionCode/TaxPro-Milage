import { environment as productionEnvironment } from './environment.prod';

/** Android Emulator's special alias for the development PC loopback interface. */
export const environment = {
  ...productionEnvironment,
  production: false,
  apiUrl: 'http://10.0.2.2:5047',
  // Pasa a true cuando exista android/app/google-services.json (Firebase). Con true y sin ese archivo,
  // registrar el push cierra la app porque Firebase no está inicializado.
  communication: { androidPushConfigured: false },
};
