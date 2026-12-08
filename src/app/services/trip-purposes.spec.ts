import { TRIP_PURPOSES } from './trip-purposes';

describe('TRIP_PURPOSES', () => {
  it('offers exactly the purposes the server accepts', () => {
    expect(TRIP_PURPOSES.map((purpose) => purpose.value).sort()).toEqual([
      'business',
      'charity',
      'medical',
      'moving',
      'personal',
    ]);
  });
});
