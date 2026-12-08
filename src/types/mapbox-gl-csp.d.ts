// El paquete no trae tipos para la ruta del build CSP: son los mismos que los de 'mapbox-gl'.
declare module 'mapbox-gl/dist/mapbox-gl-csp.js' {
  import mapboxgl from 'mapbox-gl';
  export * from 'mapbox-gl';
  export default mapboxgl;
}
