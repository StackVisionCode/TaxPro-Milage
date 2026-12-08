import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { CommunicationApiService } from './communication-api.service';
import { CommunicationRealtimeService } from './communication-realtime.service';
import { environment } from '../../environments/environment';
describe('Mobile Communication contract', () => {
  let api: CommunicationApiService;
  let http: HttpTestingController;
  let rt: { scope: jasmine.Spy; command: jasmine.Spy };
  beforeEach(() => {
    rt = {
      scope: jasmine.createSpy().and.returnValue('tenant:customer:user'),
      command: jasmine.createSpy().and.resolveTo({}),
    };
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(),
        provideHttpClientTesting(),
        { provide: CommunicationRealtimeService, useValue: rt },
      ],
    });
    api = TestBed.inject(CommunicationApiService);
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());
  it('uses direct paginated GET DTOs without client owner IDs', async () => {
    const promise = api.conversations(2);
    const req = http.expectOne(
      (r) => r.url === environment.apiUrl + '/communication/conversations'
    );
    expect(req.request.method).toBe('GET');
    expect(req.request.params.get('page')).toBe('2');
    expect(req.request.params.has('customerId')).toBeFalse();
    req.flush({ items: [], page: 2, size: 30, totalCount: 0 });
    expect((await promise).items).toEqual([]);
  });
  it('sends writes only through the established socket protocol and keeps the idempotency key', async () => {
    await api.send('conversation', 'hello', 'stable-key');
    expect(rt.command).toHaveBeenCalledOnceWith('chat.message.send', {
      conversationId: 'conversation',
      body: 'hello',
      clientKey: 'stable-key',
    });
  });
  it('rejects a response belonging to the previous account', async () => {
    const result = api.messages('conversation');
    rt.scope.and.returnValue('other-owner');
    http
      .expectOne((r) => r.url.endsWith('/conversation/messages'))
      .flush({ items: [], nextBeforeUtc: null });
    await expectAsync(result).toBeRejectedWithError('La cuenta cambio.');
  });
  it('returns every office contact in server order with no customer parameter', async () => {
    const result = api.myOffice();
    const req = http.expectOne(environment.apiUrl + '/communication/directory/my-office');
    expect(req.request.params.keys()).toEqual([]);
    req.flush([
      { userId: 'a', displayName: 'Andres', isPrimaryPreparer: true, relation: 'preparer', avatarFileId: 'f1' },
      { userId: 'b', displayName: 'Ana', isPrimaryPreparer: false, relation: 'team', avatarFileId: null },
      { userId: 'c', displayName: 'Carlos', isPrimaryPreparer: false, relation: 'office', avatarFileId: 'f2' },
    ]);
    const rows = await result;
    expect(rows.map((r) => r.userId)).toEqual(['a', 'b', 'c']);
    expect(rows.map((r) => r.relation)).toEqual(['preparer', 'team', 'office']);
    expect(rows[1].avatarFileId).toBeNull();
  });
  it('derives the relation when an older backend omits the new fields', async () => {
    const result = api.myOffice();
    http
      .expectOne(environment.apiUrl + '/communication/directory/my-office')
      .flush([{ userId: 'a', displayName: 'Andres', isPrimaryPreparer: true }]);
    expect(await result).toEqual([
      { userId: 'a', displayName: 'Andres', isPrimaryPreparer: true, relation: 'preparer', avatarFileId: null },
    ]);
  });
  it('starts a direct chat with a fresh clientKey per attempt', async () => {
    rt.command.and.resolveTo({ conversationId: 'conv', wasCreated: false });
    const first = await api.startDirect('user-1');
    await api.startDirect('user-1');
    expect(first).toEqual({ conversationId: 'conv', wasCreated: false });
    const [a, b] = rt.command.calls.all().slice(-2).map((c: any) => c.args);
    expect(a[0]).toBe('chat.conversation.start_direct');
    expect(a[1].recipientUserId).toBe('user-1');
    expect(a[1].clientKey).toBeTruthy();
    expect(a[1].clientKey).not.toBe(b[1].clientKey);
  });
  it('uses the actual read-receipt payload validated by Communication', async () => {
    await api.markRead('conversation', 'message');
    expect(rt.command.calls.mostRecent().args[0]).toBe('chat.message.mark_read');
    const payload = rt.command.calls.mostRecent().args[1];
    expect(payload.lastReadMessageId).toBe('message');
    expect(payload.clientKey).toBeTruthy();
    expect(payload.upToMessageId).toBeUndefined();
  });
});
