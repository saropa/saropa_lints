/**
 * dispose() during the awaited SDK vetting must not be followed by a spawn:
 * that daemon would outlive the suspend or shutdown that asked for none.
 */
import '../vibrancy/register-vscode-mock';
import * as assert from 'node:assert';
import * as os from 'node:os';
import * as sinon from 'sinon';
import { ScanDaemonClient } from '../../scanOnSave/scanDaemonClient';
import { ScanDaemonManager } from '../../scanOnSave/scanDaemonManager';

describe('ScanDaemonManager dispose during spawn vetting', () => {
  afterEach(() => sinon.restore());

  it('does not start a daemon', async () => {
    // Stubbed so a regression fails the assertion without launching dart.
    const start = sinon.stub(ScanDaemonClient.prototype, 'start');
    sinon.stub(ScanDaemonClient.prototype, 'listFiles').resolves([]);
    const manager = new ScanDaemonManager();
    // An unpinned temp dir: vetting succeeds, but only after an await.
    const pending = manager.listFiles(os.tmpdir(), 'essential');
    manager.dispose();
    assert.strictEqual(await pending, null);
    assert.strictEqual(start.callCount, 0);
  });
});
