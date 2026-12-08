import { showsLocalNotice } from './local-notice';

describe('showsLocalNotice', () => {
  it('leaves the notice to the push when the app is in the background', () => {
    expect(showsLocalNotice('chat', true, true)).toBeFalse();
    expect(showsLocalNotice('notifications', true, true)).toBeFalse();
  });

  it('shows it when the app is open or the device has no push', () => {
    expect(showsLocalNotice('chat', false, true)).toBeTrue();
    expect(showsLocalNotice('chat', true, false)).toBeTrue();
  });

  it('always shows an incoming call', () => {
    expect(showsLocalNotice('calls', true, true)).toBeTrue();
  });
});
