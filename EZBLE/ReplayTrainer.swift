#if DEBUG
import Foundation

/// Debug only. Launch with `-replay` to swap Bluetooth for a simulated FTMS trainer that
/// plays back real packets from a Van Rysel trainer. Lets the web side be tested in the
/// iOS Simulator, which has no Bluetooth.
enum ReplayTrainer {
    static var isEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-replay") }

    static let source = #"""
(function () {
  const PK = ["QACsBigA7QTfEc8CHACmAw==", "QADsBioAHAXGEvMCHACYAw==", "QAD9Bi8AKAX5EyMDHACMAw==", "QAAPBzIANgV7FV4DHACEAw==",
              "QAAKBzUAMgW0FWcDHACCAw==", "QAAmBzQARgXRFWwDHAC5Aw==", "QABeBzEAcAVaEbsCHADMAw==", "QACVBzEAmQXoD4ECHADLAw=="];
  const B = '-0000-1000-8000-00805f9b34fb', u = (h) => '0000' + h + B;
  const props = (o) => Object.assign({ broadcast: false, read: false, writeWithoutResponse: false, write: false, notify: false,
    indicate: false, authenticatedSignedWrites: false, reliableWrite: false, writableAuxiliaries: false }, o);
  const SV = [{ id: 's5', uuid: u('1826') }, { id: 's6', uuid: u('1818') }];
  const CH = {
    s5: [{ id: 'c8', uuid: u('2ad2'), properties: props({ notify: true }) },
         { id: 'c9', uuid: u('2ad9'), properties: props({ write: true, writeWithoutResponse: true, indicate: true }) },
         { id: 'c10', uuid: u('2ada'), properties: props({ notify: true }) }],
    s6: [{ id: 'c11', uuid: u('2a63'), properties: props({ notify: true }) }]
  };
  const real = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ezble;
  const log = (text) => { try { real.postMessage({ cmd: 'log', level: 'replay', text: text }); } catch (e) {} };
  const ev = (o) => setTimeout(() => window.__ezble.event(Object.assign({ device: 'DEV' }, o)), 20);
  let timer = null, i = 0;
  window.__ezbleTestHandler = {
    postMessage: async (m) => {
      if (m.cmd === 'log') { if (real) real.postMessage(m); return null; }
      log(m.cmd + ' ' + (m.uuid || m.characteristic || '') + (m.value ? ' ' + m.value : ''));
      switch (m.cmd) {
        case 'availability': return true;
        case 'requestDevice': return { id: 'DEV', name: 'VANRYSEL-HT-f695 (replay)' };
        case 'connect': return null;
        case 'disconnect': clearInterval(timer); timer = null; ev({ type: 'disconnected' }); return null;
        case 'getServices': { const l = SV.filter((s) => !m.uuid || s.uuid === m.uuid); if (!l.length) throw new Error('NotFoundError: No Services'); return l; }
        case 'getCharacteristics': { const l = (CH[m.service] || []).filter((c) => !m.uuid || c.uuid === m.uuid); if (!l.length) throw new Error('NotFoundError: No Characteristics'); return l; }
        case 'notify':
          if (m.characteristic === 'c8' && m.enable && !timer) {
            timer = setInterval(() => ev({ type: 'value', characteristic: 'c8', value: PK[(i++) % PK.length] }), 250);
          }
          return null;
        case 'write':
          if (m.characteristic === 'c9') {
            const op = atob(m.value).charCodeAt(0);
            ev({ type: 'value', characteristic: 'c9', value: btoa(String.fromCharCode(0x80, op, 1)) });
          }
          return null;
        default: throw new Error('NotSupportedError: not simulated');
      }
    }
  };

  // Drive the page: pair, start a workout, then report what it shows.
  const clickText = (text) => {
    const el = Array.from(document.querySelectorAll('button, a')).find((b) => b.innerText && b.innerText.trim().startsWith(text));
    log('click "' + text + '": ' + (el ? 'found' : 'NOT FOUND'));
    if (el) el.click();
  };
  window.addEventListener('load', () => {
    setTimeout(() => clickText('Connect trainer'), 4000);
    setTimeout(() => clickText('Start workout'), 10000);
    let n = 0;
    const report = setInterval(() => {
      log('page [' + document.visibilityState + ', hidden=' + document.hidden + ', focus=' + document.hasFocus() + ']: ' +
          document.body.innerText.replace(/\s+/g, ' ').slice(0, 160));
      if (++n >= 12) clearInterval(report);
    }, 2000);
  });
})();
"""#
}
#endif
