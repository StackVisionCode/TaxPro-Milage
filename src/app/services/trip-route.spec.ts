import { GpsPoint } from '../models/interfaces';
import { extendsRoute, isRouteIncomplete, metersBetween, routeSegments, topSpeedMph } from './trip-route';

/** Punto a `meters` al norte del origen. */
const at = (meters: number, seconds: number, changes: Partial<GpsPoint> = {}): GpsPoint => ({
  latitude: 25.76 + meters / 111_195,
  longitude: -80.19,
  accuracy: 5,
  speed: 0,
  timestamp: seconds * 1000,
  ...changes,
});

describe('trip-route', () => {
  it('adds real movement, also when the phone does not report speed', () => {
    expect(extendsRoute(at(0, 0), at(12, 3, { speed: 4 }))).toBeTrue();
    expect(extendsRoute(at(0, 0), at(20, 3, { speed: undefined }))).toBeTrue();
  });
  it('ignores the drift of a parked vehicle', () => {
    expect(extendsRoute(at(0, 0), at(8, 3, { speed: 4 }))).toBeFalse();
    expect(extendsRoute(at(0, 0), at(30, 60, { accuracy: 45 }))).toBeFalse();
  });
  it('ignores impossible jumps and positions older than the last point', () => {
    expect(extendsRoute(at(0, 0), at(5000, 3, { speed: 20 }))).toBeFalse();
    expect(extendsRoute(at(0, 10), at(100, 9, { speed: 20 }))).toBeFalse();
  });
  it('accepts a poor position only after a while and when the advance is larger than the error', () => {
    expect(extendsRoute(at(0, 0), at(300, 10, { accuracy: 80, speed: 20 }))).toBeFalse();
    expect(extendsRoute(at(0, 0), at(600, 40, { accuracy: 80 }))).toBeTrue();
    expect(extendsRoute(at(0, 0), at(70, 40, { accuracy: 80, speed: 20 }))).toBeFalse();
    expect(extendsRoute(at(0, 0), at(900, 40, { accuracy: 150 }))).toBeFalse();
  });
  it('trusts the server about an incomplete route and applies the same rule to a trip not synced yet', () => {
    const jump = [at(0, 0), at(1750, 600)];
    expect(isRouteIncomplete({ route: jump })).toBeTrue();
    expect(isRouteIncomplete({ route: [at(0, 0), at(100, 5), at(200, 10)] })).toBeFalse();
    expect(isRouteIncomplete({ route: [] })).toBeFalse();
    expect(isRouteIncomplete({ route: jump, routeIncomplete: false })).toBeFalse();
  });
  it('does not show a top speed lower than the average', () => {
    expect(topSpeedMph({ maxSpeedMph: 45, averageSpeedMph: 30 })).toBe(45);
    expect(topSpeedMph({ maxSpeedMph: 0, averageSpeedMph: 30 })).toBeNull();
    expect(topSpeedMph({})).toBeNull();
  });
  it('splits the recorded road from the jumps without signal', () => {
    const segments = routeSegments([at(0, 0), at(100, 5), at(5000, 300), at(5100, 305)]);
    expect(segments.map((s) => [s.gap, s.points.length])).toEqual([
      [false, 2],
      [true, 2],
      [false, 2],
    ]);
    expect(metersBetween(at(0, 0), at(1000, 1))).toBeCloseTo(1000, 0);
  });
});
