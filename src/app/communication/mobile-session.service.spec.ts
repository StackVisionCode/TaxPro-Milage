import { TestBed } from '@angular/core/testing';
import { Subject, Observable } from 'rxjs';
import { MobileSessionService } from './mobile-session.service';
import { CommunicationRealtimeService } from './communication-realtime.service';
import { CommunicationApiService } from './communication-api.service';
import { CustomerTokenService } from '../services/customer-token.service';
import { PeerConnectionFactory } from './media/peer-connection-factory';
import { MeetingRtcService } from './meeting-rtc.service';
import { MeetingSfuService } from './meeting-sfu.service';
import { MediaPolicyDto } from './media/media-policy.model';
import { incomingRing } from './incoming-ring';
describe('Mobile call lifecycle', () => {
  let calls: MobileSessionService;
  let events: Map<string, Subject<unknown>>;
  let command: jasmine.Spy;
  let account: Subject<void>;
  let leave: jasmine.Spy;
  let callDetail: jasmine.Spy;
  const event = (name: string) => {
    if (!events.has(name)) events.set(name, new Subject());
    return events.get(name)!;
  };
  beforeEach(() => {
    events = new Map();
    command = jasmine.createSpy().and.resolveTo({});
    account = new Subject();
    callDetail = jasmine.createSpy();
    leave = jasmine.createSpy();
    const empty = new Subject();
    TestBed.configureTestingModule({
      providers: [
        {
          provide: CommunicationRealtimeService,
          useValue: {
            on: (name: string) => event(name),
            accountChanged$: account,
            reconnected$: empty,
            command,
            emitNoAck: () => undefined,
          },
        },
        { provide: CommunicationApiService, useValue: { callDetail } },
        { provide: CustomerTokenService, useValue: { decodeToken: () => ({ sub: 'me' }) } },
        { provide: PeerConnectionFactory, useValue: { create: () => undefined } },
        { provide: MeetingSfuService, useValue: { leave, isActive: () => false } },
        {
          provide: MeetingRtcService,
          useValue: {
            onSnapshot: () => empty,
            onParticipantChanged: () => empty,
            onSignalFrom: () => empty,
            onStateChanged: () => empty,
            onYouRemoved: () => empty,
            onParticipantDenied: () => empty,
            onRecordingStateChanged: () => empty,
            onRecordingConsentRequested: () => empty,
          },
        },
      ],
    });
    calls = TestBed.inject(MobileSessionService);
  });
  const incoming = {
    callId: 'call-a',
    callerUserId: 'office-user',
    callerDisplayName: 'Oficina',
    calleeUserId: 'me',
    kind: 'Video',
    conversationId: null,
    ringingAtUtc: new Date().toISOString(),
  };
  it('rings globally without accessing camera or accepting automatically', () => {
    event('call.incoming').next(incoming);
    expect(calls.session()?.phase).toBe('incoming');
    expect(calls.local()).toBeNull();
    expect(command).not.toHaveBeenCalled();
  });
  it('rejects through call.reject before clearing the overlay', async () => {
    event('call.incoming').next(incoming);
    await calls.hangup();
    expect(command.calls.mostRecent().args[0]).toBe('call.reject');
    expect(command.calls.mostRecent().args[1].callId).toBe('call-a');
    expect(calls.session()).toBeNull();
  });
  const ringing = {
    id: 'call-a',
    kind: 'Audio',
    status: 'Ringing',
    direction: 'incoming',
    ringingAtUtc: new Date(Date.now() - 90_000).toISOString(),
    counterpart: { userId: 'office-user', displayName: 'Maria Perez' },
    conversationId: null,
  };
  it('answers from the phone screen with the app just opened', async () => {
    callDetail.and.resolveTo(ringing);
    const accept = spyOn(calls, 'accept').and.resolveTo();
    const done = calls.onRingAnswer({ callId: 'call-a', video: false, accion: 'aceptar' });
    expect(calls.session()?.title).toBe('Tu oficina');
    expect(calls.answering()).toBeTrue();
    await done;
    expect(calls.session()?.title).toBe('Maria Perez');
    expect(accept).toHaveBeenCalledTimes(1);
  });
  it('tells the person when the call ended before it could be answered', async () => {
    callDetail.and.resolveTo({ ...ringing, status: 'MissedCall' });
    await calls.onRingAnswer({ callId: 'call-a', video: false, accion: 'aceptar' });
    expect(calls.session()).toBeNull();
    expect(calls.answering()).toBeFalse();
    expect(calls.notice()).toBe('La llamada ya terminó.');
  });
  it('rejects from the phone screen without opening the call', async () => {
    event('call.incoming').next(incoming);
    await calls.onRingAnswer({ callId: 'call-a', video: true, accion: 'rechazar' });
    expect(command.calls.mostRecent().args[0]).toBe('call.reject');
    expect(calls.session()).toBeNull();
  });
  it('shows a call that is still ringing after more than a minute', async () => {
    callDetail.and.resolveTo(ringing);
    await calls.onRingAnswer({ callId: 'call-a', video: false, accion: 'mostrar' });
    expect(calls.session()?.phase).toBe('incoming');
  });
  it('closes the incoming call answered elsewhere but never one in progress', async () => {
    event('call.incoming').next(incoming);
    event('call.state_changed').next({ callId: 'call-a', status: 'Active' });
    await calls.onRingAnswer({ callId: 'call-a', video: true, accion: 'terminada' });
    expect(calls.session()?.phase).toBe('active');
    calls.cleanup();
    event('call.incoming').next(incoming);
    await calls.onRingAnswer({ callId: 'call-a', video: true, accion: 'terminada' });
    expect(calls.session()).toBeNull();
  });
  it('cancels a call it was still connecting', async () => {
    callDetail.and.returnValue(new Promise(() => undefined));
    void calls.onRingAnswer({ callId: 'call-a', video: false, accion: 'aceptar' });
    expect(calls.answering()).toBeTrue();
    await calls.onRingAnswer({ callId: 'call-a', video: false, accion: 'rechazar' });
    expect(calls.session()).toBeNull();
    expect(command.calls.allArgs().map((args) => args[0])).toEqual(['call.reject']);
  });
  describe('with the phone locked', () => {
    let shown: jasmine.Spy;
    let release: jasmine.Spy;
    beforeEach(() => {
      shown = spyOn(incomingRing, 'callShown');
      release = spyOn(incomingRing, 'releaseLock');
      incomingRing.locked.set(true);
      TestBed.tick();
    });
    afterEach(() => incomingRing.locked.set(false));
    it('keeps the app covered until the call is on screen and locks again when it ends', async () => {
      expect(shown).not.toHaveBeenCalled();
      expect(release).not.toHaveBeenCalled();
      event('call.incoming').next(incoming);
      TestBed.tick();
      await new Promise((done) => setTimeout(done, 100));
      expect(shown).toHaveBeenCalledTimes(1);
      calls.cleanup();
      TestBed.tick();
      expect(release).toHaveBeenCalledTimes(1);
    });
    it('does not lock the app when the person unlocks during the call', () => {
      event('call.incoming').next(incoming);
      TestBed.tick();
      incomingRing.locked.set(false);
      TestBed.tick();
      expect(release).not.toHaveBeenCalled();
      expect(calls.session()).not.toBeNull();
    });
    it('says why the call could not be answered', async () => {
      callDetail.and.resolveTo({ ...ringing, status: 'Ended' });
      await calls.onRingAnswer({ callId: 'call-a', video: false, accion: 'aceptar' });
      expect(release).toHaveBeenCalledWith('La llamada ya terminó.');
    });
  });
  it('does not hide a failed hangup as successful', async () => {
    event('call.incoming').next(incoming);
    command.and.rejectWith(new Error('offline'));
    await expectAsync(calls.hangup()).toBeRejected();
    expect(calls.session()?.id).toBe('call-a');
  });
  it('cleans local media and call state on account changes', () => {
    event('call.incoming').next(incoming);
    account.next();
    expect(calls.session()).toBeNull();
    expect(leave).toHaveBeenCalled();
  });
  it('does not replace an existing incoming call with another one', () => {
    event('call.incoming').next(incoming);
    event('call.incoming').next({ ...incoming, callId: 'call-b' });
    expect(calls.session()?.id).toBe('call-a');
  });
  it('only requests recording consent for the current call', () => {
    event('call.incoming').next(incoming);
    event('call.recording.consent_requested').next({ callId: 'other' });
    expect(calls.consent()).toBeNull();
    event('call.recording.consent_requested').next({ callId: 'call-a' });
    expect(calls.consent()?.id).toBe('call-a');
  });
  it('keeps the call with audio only in the background and restores the camera on return', () => {
    event('call.incoming').next(incoming);
    const audio = { enabled: true, stop: () => undefined };
    const video = { enabled: true, stop: () => undefined };
    calls.local.set({
      getTracks: () => [audio, video],
      getVideoTracks: () => [video],
    } as unknown as MediaStream);
    calls.videoEnabled.set(true);
    calls.setBackground(true);
    expect(calls.session()?.id).toBe('call-a');
    expect([audio.enabled, video.enabled]).toEqual([true, false]);
    calls.setBackground(false);
    expect(video.enabled).toBeTrue();
  });
});
