/**
 * Único punto de entrada de Mapbox GL JS en la app.
 *
 * Se usa el build CSP, cuyo Web Worker es un archivo aparte (`assets/mapbox/mapbox-gl-csp-worker.js`,
 * copiado tal cual desde node_modules por `angular.json`). Con el build normal (`mapbox-gl`) el
 * worker se arma convirtiendo a texto el código ya empaquetado; Angular reescribe los `async` de
 * Mapbox con un helper que dentro del worker no existe (`ReferenceError: F is not defined`) y el
 * mapa nunca termina de cargar. El build `mapbox-gl/esm` tampoco sirve: pide un `worker.js` que el
 * build de Angular no copia.
 */
import mapboxgl from 'mapbox-gl/dist/mapbox-gl-csp.js';
import type { GeoJSONSource } from 'mapbox-gl';

mapboxgl.workerUrl = new URL('assets/mapbox/mapbox-gl-csp-worker.js', document.baseURI).href;

export const Map = mapboxgl.Map;
export type Map = mapboxgl.Map;
export const Marker = mapboxgl.Marker;
export type Marker = mapboxgl.Marker;
export const LngLatBounds = mapboxgl.LngLatBounds;
export type LngLatBounds = mapboxgl.LngLatBounds;
export type { GeoJSONSource };
