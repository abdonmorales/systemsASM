// End-to-end tests for os.asm, using the simulator inside the LC3Tools app.
// Run from the repository root:  tests/run.sh
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');

const app = process.env.LC3TOOLS_APP || '/Applications/LC3Tools.app';
const lc3 = require(path.join(app, 'Contents/Resources/app.asar.unpacked/node_modules',
    'lc3interface/build/Release/lc3interface.node'));

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'lc3os-'));
fs.copyFileSync(path.join(__dirname, '..', 'os.asm'), path.join(tmp, 'os.asm'));
lc3.Init();
lc3.Assemble(path.join(tmp, 'os.asm'));
const obj = path.join(tmp, 'os.obj');

const sleep = () => new Promise(r => setImmediate(r));
const reg = n => lc3.GetRegValue(n);
const mem = a => lc3.GetMemValue(a);
let failures = 0;
function check(name, ok, detail) {
    if (!ok) failures++;
    console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok || detail === undefined ? '' : ': ' + JSON.stringify(detail)}`);
}

class Machine {
    constructor() {
        lc3.Init();
        lc3.SetIgnorePrivilege(false);
        lc3.LoadObjectFile(obj);
        lc3.SetRegValue('pc', 0x0500);
        lc3.RestartMachine();
        lc3.ClearInput();
        this.out = '';
        this.done = true;
    }
    start() {
        this.done = false;
        this.stopped = new Promise((res, rej) => lc3.Run(e => { this.done = true; e ? rej(e) : res(); }));
    }
    drain() { this.out += lc3.GetAndClearOutput(); }
    // Let the machine execute at least n more instructions.
    async spin(n = 3000) {
        const goal = lc3.GetInstExecCount() + n;
        while (!this.done && lc3.GetInstExecCount() < goal) await sleep();
        this.drain();
    }
    async waitFor(text, from = 0, limit = 3e6) {
        const goal = lc3.GetInstExecCount() + limit;
        while (!this.done && !this.out.includes(text, from) && lc3.GetInstExecCount() < goal) {
            await sleep();
            this.drain();
        }
        this.drain();
        return this.out.includes(text, from);
    }
    async type(s) {
        for (const c of s) { lc3.AddInput(c); await this.spin(600); }
    }
    async pause() {
        if (!this.done) { lc3.Pause(); await this.stopped; }
        this.drain();
    }
    // Type one line and return what the shell printed before the next prompt.
    async command(line, enter = '\n') {
        const from = this.out.length;
        await this.type(line + enter);
        await this.waitFor('lc3> ', from);
        return this.out.slice(from);
    }
}

async function shellSession() {
    const m = new Machine();
    m.start();
    check('boots to a prompt', await m.waitFor('lc3> '), m.out);

    const cases = [
        ['echo x', 'x'], ['x', 'unknown command'], ['', null], ['   ', null],
        ['echo  two  spaces', 'two  spaces'], ['help', 'help echo calc hex halt'],
        ['halted', 'unknown command'], ['halt now', 'usage: halt'], ['ech', 'unknown command'],
        ['hex 0', 'x0000'], ['hex 42', 'x002A'], ['hex 65535', 'xFFFF'], ['hex 48879', 'xBEEF'],
        ['hex 65536', 'overflow'], ['hex 70000', 'overflow'], ['hex', 'usage: hex N'],
        ['hex 12a', 'usage: hex N'], ['hex -1', 'usage: hex N'],
        ['calc 12 + 8', '20'], ['calc -2 - 3', '-5'], ['calc 5-3', '2'], ['calc 5 - -3', '8'],
        ['calc 0 + 0', '0'], ['calc 10000 + 205', '10205'], ['calc -32768 + 0', '-32768'],
        ['calc 32767 + 0', '32767'], ['calc 32767 + 1', 'overflow'], ['calc -32768 - 1', 'overflow'],
        ['calc 0 - -32768', 'overflow'], ['calc -1 - -32768', '32767'], ['calc -32768 + -1', 'overflow'],
        ['calc 32768 + 0', 'overflow'], ['calc -32769 + 0', 'overflow'],
        ['calc', 'usage: calc A + B or calc A - B'], ['calc 1 * 2', 'usage: calc A + B or calc A - B'],
        ['calc 1 +', 'usage: calc A + B or calc A - B'], ['calc 1 + 2 3', 'usage: calc A + B or calc A - B'],
    ];
    for (const [line, want] of cases) {
        const got = await m.command(line);
        const expected = `${line}\n${want === null ? '' : want + '\n'}lc3> `;
        check(JSON.stringify(line), got === expected, got);
    }

    check('CR ends a line', (await m.command('echo cr', '\r')) === 'echo cr\ncr\nlc3> ');
    check('LF after CR is ignored', (await m.command('\necho lf')) === 'echo lf\nlf\nlc3> ');
    check('Backspace edits', (await m.command('echo ab\bc')).endsWith('\nac\nlc3> '));
    check('Delete edits', (await m.command('echo ab\x7fc')).endsWith('\nac\nlc3> '));
    check('Backspace at column zero', (await m.command('\b\becho z')) === 'echo z\nz\nlc3> ');

    const full = 'echo ' + 'a'.repeat(58);
    check('63 characters accepted', (await m.command(full)) === `${full}\n${'a'.repeat(58)}\nlc3> `);
    const long = 'halt' + ' '.repeat(59) + 'x';
    const got = await m.command(long);
    check('64 characters rejected', got.includes('line too long') && !m.done, got);
    check('shell works after rejection', (await m.command('echo ok')) === 'echo ok\nok\nlc3> ');

    // Repeat both utilities and confirm the user stack does not creep.
    for (let i = 0; i < 5; i++) { await m.command('calc 1 + 1'); await m.command('hex 7'); }
    await m.pause();
    const r6 = reg('r6');
    check('user stack is shallow while waiting', r6 <= 0xFE00 && r6 >= 0xFDF0, r6.toString(16));
    check('still in user mode', (reg('psr') & 0x8000) !== 0);
    check('no keys dropped', mem(0x2012) === 0, mem(0x2012));

    m.start();
    await m.type('halt\n');
    await m.waitFor('\u0000never', m.out.length, 200000);
    check('halt stops the machine', m.done, m.out.slice(-80));
    await m.pause();
}

// Replace the shell with a spin loop so nothing consumes the queue.
async function queueWithoutConsumer() {
    const m = new Machine();
    lc3.SetMemValue(0x3000, 0x0FFF);
    m.start();
    await m.spin();
    await m.type('HELLO');
    await m.pause();
    const slots = () => [...Array(16)].map((_, i) => mem(0x2000 + i));
    check('HELLO is queued', String(slots().slice(0, 5)) === '72,69,76,76,79', slots());
    check('HEAD 5, TAIL 0, DROPS 0', mem(0x2010) === 5 && mem(0x2011) === 0 && mem(0x2012) === 0);
    check('user code saw no echo', m.out === '', m.out);
    m.start();
    await m.type('FGHIJKLMNOP');
    await m.pause();
    check('full queue keeps 15, drops the 16th',
        mem(0x2010) === 15 && mem(0x2011) === 0 && mem(0x2012) === 1 && mem(0x200F) === 0,
        [mem(0x2010), mem(0x2011), mem(0x2012), mem(0x200F)]);
}

// Interrupt the machine while the shell is stopped mid-program, and check
// that the ISR gives back every register.
async function isrPreservesState() {
    const m = new Machine();
    lc3.SetMemValue(0x3000, 0x0FFF);
    m.start();
    await m.spin();
    await m.pause();
    [0, 1, 2, 3, 4, 5, 7].forEach(i => lc3.SetRegValue('r' + i, 0x1110 + i));
    lc3.SetRegValue('r6', 0xFE00);
    const before = [0, 1, 2, 3, 4, 5, 6, 7].map(i => reg('r' + i));
    const psr = reg('psr');
    m.start();
    await m.type('k');
    await m.pause();
    const after = [0, 1, 2, 3, 4, 5, 6, 7].map(i => reg('r' + i));
    check('ISR ran', mem(0x2000) === 0x6B && mem(0x2010) === 1);
    check('ISR preserves R0-R7 and PSR', String(before) === String(after) && reg('psr') === psr, after);
}

// Keys typed faster than the shell can take them must never execute a
// damaged line.
async function burstOfKeys() {
    const m = new Machine();
    m.start();
    await m.waitFor('lc3> ');
    const from = m.out.length;
    for (const c of 'echo ' + 'b'.repeat(40)) lc3.AddInput(c);
    await m.spin(100000);
    await m.type('\n');
    await m.waitFor('lc3> ', from);
    const lost = m.out.slice(from);
    const dropped = mem(0x2012);
    check('a burst either survives whole or is discarded',
        dropped === 0 ? lost.includes('\n' + 'b'.repeat(40) + '\n') : lost.includes('keys lost'),
        { dropped, lost });
    console.log(`     (burst dropped ${dropped} keys)`);
    check('shell recovers after a burst', (await m.command('echo ok')) === 'echo ok\nok\nlc3> ');
    await m.pause();
}

(async () => {
    await shellSession();
    await queueWithoutConsumer();
    await isrPreservesState();
    await burstOfKeys();
    console.log(failures ? `${failures} failed` : 'all tests passed');
    process.exit(failures ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
