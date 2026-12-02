// vanta-adminmenu page. Every button asks the server (through the client); the server checks the staff rank,
// the target and the values, and answers. What is shown here is only what the server said this rank may use.
(() => {
    const IN_GAME = typeof window.GetParentResourceName === 'function';
    const $ = (s) => document.querySelector(s);
    const esc = (t) => String(t ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const money = (n) => '$' + Math.round(Number(n) || 0).toLocaleString('en-US');

    const ICONS = {
        shield: '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10Z"/>',
        user: '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
        users: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18 14a6.5 6.5 0 0 1 3.5 6"/>',
        server: '<rect x="3" y="4" width="18" height="7" rx="2"/><rect x="3" y="13" width="18" height="7" rx="2"/><path d="M7 7.5h.01M7 16.5h.01"/>',
        car: '<path d="M5 17h14M3 13l2-6h14l2 6v4H3Z"/><circle cx="7" cy="17" r="2"/><circle cx="17" cy="17" r="2"/>',
        code: '<path d="m8 6-6 6 6 6M16 6l6 6-6 6"/>',
    };
    const icon = (name) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${ICONS[name] || ''}</svg>`;

    const post = (event, data) =>
        IN_GAME
            ? fetch(`https://${GetParentResourceName()}/${event}`, { method: 'POST', body: JSON.stringify(data || {}) })
                .then((r) => r.json())
                .catch(() => ({ error: 'error', message: 'Something went wrong' }))
            : Promise.resolve(window.AdminPreview(event, data || {}));
    const act = (action, data) => post('action', { action, data: data || {} });

    let toastTimer;
    function toast(text, ok) {
        const el = $('#toast');
        el.textContent = text;
        el.className = `toast ${ok ? 'ok' : 'err'}`;
        clearTimeout(toastTimer);
        toastTimer = setTimeout(() => el.classList.add('is-hidden'), 3000);
    }
    const done = (res, okText) => {
        if (!res || res.error) { toast((res && res.message) || 'Something went wrong', false); return false; }
        if (okText) toast(okText, true);
        return true;
    };

    function copy(text) {
        const el = $('#clip');
        el.value = text;
        el.select();
        try { document.execCommand('copy'); } catch (e) { /* the copy just doesn't happen */ }
        el.blur();
    }

    // ══ state ════════════════════════════════════════════════════════════
    const S = { view: 'players', data: null, selected: null, details: null, search: '', vsearch: '', vcat: '', toggles: {} };
    const can = (a) => !!(S.data && S.data.allowed && S.data.allowed[a]);
    const NAV = [
        ['self', 'Yourself', 'user', () => ['noclip', 'invisible', 'godmode', 'names', 'blips'].some(can)],
        ['players', 'Players', 'users', () => can('open')],
        ['server', 'Server', 'server', () => ['weather', 'time', 'announce', 'stash'].some(can)],
        ['vehicles', 'Vehicles', 'car', () => ['spawnvehicle', 'deletevehicle', 'fixvehicle', 'maxmods', 'ownvehicle'].some(can)],
        ['dev', 'Developer', 'code', () => can('devtools')],
    ];

    function side() {
        $('#brandIcon').innerHTML = icon('shield');
        $('#rank').textContent = (S.data && S.data.me && S.data.me.rank) || '';
        $('#nav').innerHTML = NAV.filter((n) => n[3]()).map(([id, label, ic]) =>
            `<button type="button" class="${S.view === id ? 'is-active' : ''}" data-nav="${id}">${icon(ic)}${label}</button>`).join('');
    }

    function render() {
        const view = VIEWS[S.view] || VIEWS.players;
        $('#main').innerHTML = view();
        if (view.after) view.after();
    }

    function go(view) {
        S.view = view;
        side();
        render();
    }

    // Two clicks for the buttons that can't be undone (kick, ban, kill...)
    function confirmClick(btn) {
        if (btn.classList.contains('is-confirm')) return true;
        const label = btn.textContent;
        btn.classList.add('is-confirm');
        btn.textContent = 'Click again';
        setTimeout(() => { btn.classList.remove('is-confirm'); btn.textContent = label; }, 3000);
        return false;
    }

    // ══ views ════════════════════════════════════════════════════════════
    const toggle = (kind, label) => can(kind)
        ? `<button type="button" class="toggle ${S.toggles[kind] ? 'is-on' : ''}" data-toggle="${kind}">${label}<i></i></button>` : '';
    const field = (label, inner) => `<label class="field"><span>${label}</span>${inner}</label>`;
    const options = (list, value, text, selected) => list.map((o) =>
        `<option value="${esc(value(o))}" ${String(value(o)) === String(selected) ? 'selected' : ''}>${esc(text(o))}</option>`).join('');

    const VIEWS = {};

    VIEWS.self = () => {
        const me = S.data.me.id;
        return `
        <h1>Yourself</h1><p class="sub">These only turn on when the server agrees.</p>
        <div class="toggles">
            ${toggle('noclip', 'Noclip')}${toggle('invisible', 'Invisible')}${toggle('godmode', 'God mode')}
            ${toggle('names', 'Names over heads')}${toggle('blips', 'Player blips')}
        </div>
        <div class="card" style="margin-top:14px"><h3>Quick</h3><div class="btns">
            ${can('revive') ? `<button class="btn" data-act="revive" data-target="${me}">Revive me</button>` : ''}
            ${can('heal') ? `<button class="btn" data-act="heal" data-target="${me}">Heal me</button>` : ''}
            ${can('clothing') ? `<button class="btn" data-act="clothing" data-target="${me}">Clothing menu</button>` : ''}
        </div></div>`;
    };

    function playerList() {
        const q = S.search.toLowerCase();
        const list = (S.data.players || []).filter((p) => !q || `${p.id} ${p.name} ${p.character || ''} ${p.citizenid || ''}`.toLowerCase().includes(q));
        if (!list.length) return '<div class="empty">No players</div>';
        return list.map((p) => `
            <button type="button" class="prow ${S.selected === p.id ? 'is-active' : ''}" data-player="${p.id}">
                <span class="id">${p.id}</span>
                <span><strong>${esc(p.character && p.character.trim() ? p.character : p.name)}</strong><small>${esc(p.name)}${p.job ? ' · ' + esc(p.job) : ''}</small></span>
                ${p.rank ? `<span class="pill accent">${esc(p.rank)}</span>` : ''}
            </button>`).join('');
    }

    function playerDetail() {
        const d = S.details;
        if (!S.selected) return '<div class="empty">Pick a player</div>';
        if (!d) return '<div class="empty">Loading…</div>';
        if (d.error) return `<div class="empty">${esc(d.message || 'Not available')}</div>`;
        const t = d.id;
        const btn = (a, label, cls) => can(a) ? `<button class="btn ${cls || ''}" data-act="${a}" data-target="${t}">${label}</button>` : '';
        const jobs = S.data.jobs || [], gangs = S.data.gangs || [];
        const grades = (list, name) => ((list.find((j) => j.name === name) || list[0] || {}).grades || []);
        const groupForm = (kind, list) => can('set' + kind) ? `
            <form class="form" data-form="set${kind}">
                ${field(kind === 'job' ? 'Job' : 'Gang', `<select name="name" data-grades="${kind}">${options(list, (j) => j.name, (j) => j.label)}</select>`)}
                ${field('Grade', `<select name="grade" id="${kind}Grades">${options(grades(list), (g) => g.grade, (g) => `${g.grade} · ${g.name}`)}</select>`)}
                <button class="btn primary">Set ${kind}</button>
            </form>` : '';
        return `
        <div class="card">
            <div class="who"><div><strong>${esc(d.character && d.character.trim() ? d.character : d.name)}</strong>
                <div class="v-faint" style="font-size:12px">ID ${t} · ${esc(d.name)}${d.citizenid ? ' · ' + esc(d.citizenid) : ''}</div></div>
                <span class="pill ${d.rank !== 'user' ? 'accent' : ''}">${esc(d.rank)}</span></div>
            <div class="facts">
                ${d.money ? `<div class="fact"><small>Cash</small><span>${money(d.money.cash)}</span></div><div class="fact"><small>Bank</small><span>${money(d.money.bank)}</span></div>` : ''}
                ${d.job ? `<div class="fact"><small>Job</small><span>${esc(d.job.label)} · ${esc(d.job.grade)}${d.job.onduty ? '' : ' (off duty)'}</span></div>` : ''}
                ${d.gang ? `<div class="fact"><small>Gang</small><span>${esc(d.gang.label)} · ${esc(d.gang.grade)}</span></div>` : ''}
                <div class="fact"><small>Warnings</small><span>${Number(d.warnings) || 0}</span></div>
            </div>
        </div>
        <div class="card"><h3>Position</h3><div class="btns">
            ${btn('goto', 'Go to')}${btn('bring', 'Bring')}${btn('intovehicle', 'Sit in their vehicle')}${btn('spectate', 'Spectate')}
        </div></div>
        <div class="card"><h3>Health</h3><div class="btns">
            ${btn('revive', 'Revive')}${btn('heal', 'Heal')}${btn('freeze', d.frozen ? 'Unfreeze' : 'Freeze', d.frozen ? 'is-on' : '')}${btn('kill', 'Kill', 'danger')}
        </div></div>
        ${can('inventory') || can('clothing') ? `<div class="card"><h3>Look</h3><div class="btns">${btn('inventory', 'Open inventory')}${btn('clothing', 'Clothing menu')}</div></div>` : ''}
        ${can('giveitem') || can('givemoney') ? `<div class="card"><h3>Give</h3>
            ${can('giveitem') ? `<form class="form" data-form="giveitem">
                ${field('Item', `<input name="item" list="itemList" autocomplete="off" placeholder="water_bottle">`)}
                ${field('Amount', '<input name="amount" type="number" min="1" value="1">')}
                <button class="btn primary">Give item</button></form>
                <datalist id="itemList">${options(S.data.items || [], (i) => i.name, (i) => i.label)}</datalist>` : ''}
            ${can('givemoney') ? `<form class="form" data-form="givemoney">
                ${field('Account', `<select name="kind">${options(S.data.moneyTypes || [], (m) => m, (m) => m)}</select>`)}
                ${field('Amount', '<input name="amount" type="number" min="1" value="100">')}
                <button class="btn primary">Give money</button></form>` : ''}
        </div>` : ''}
        ${can('setjob') || can('setgang') ? `<div class="card"><h3>Job and gang</h3>${groupForm('job', jobs)}${groupForm('gang', gangs)}</div>` : ''}
        ${can('warn') || can('kick') || can('ban') ? `<div class="card"><h3>Discipline</h3>
            <form class="form" data-form="discipline">
                ${field('Reason', '<input name="reason" maxlength="200" placeholder="Reason">')}
                ${can('ban') ? field('Ban length', `<select name="banlength">${(S.data.banLengths || []).map((l, i) => (l.permanent && !can('permaban')) ? '' : `<option value="${i + 1}">${esc(l.label)}</option>`).join('')}</select>`) : ''}
            </form>
            <div class="btns" style="margin-top:10px">${btn('warn', 'Warn')}${btn('kick', 'Kick', 'danger')}${btn('ban', 'Ban', 'danger')}</div>
        </div>` : ''}
        ${can('permissions') ? `<div class="card"><h3>Staff rank</h3><form class="form" data-form="permissions">
            ${field('Rank', `<select name="rank">${options(S.data.ranks || [], (r) => r, (r) => r, d.rank)}</select>`)}
            <button class="btn primary">Set rank</button></form></div>` : ''}`;
    }

    VIEWS.players = () => `
        <div class="split">
            <div class="plist">
                <div style="display:flex;gap:6px"><input class="search" id="psearch" placeholder="Search name, ID, citizen ID" value="${esc(S.search)}" style="flex:1">
                <button class="btn" data-refresh>Refresh</button></div>
                <div class="plist__rows" id="prows">${playerList()}</div>
            </div>
            <div class="detail" id="pdetail">${playerDetail()}</div>
        </div>`;
    VIEWS.players.after = () => {
        const s = $('#psearch');
        if (s) s.addEventListener('input', () => { S.search = s.value; $('#prows').innerHTML = playerList(); });
    };

    VIEWS.server = () => `
        <h1>Server</h1><p class="sub">Weather and time go through vanta-weathersync.</p>
        ${can('weather') ? `<div class="card"><h3>Weather</h3><div class="grid">
            ${(S.data.weathers || []).map((w) => `<button class="btn" data-weather="${esc(w)}">${esc(w.charAt(0) + w.slice(1).toLowerCase())}</button>`).join('')}
        </div></div>` : ''}
        ${can('time') ? `<div class="card"><h3>Time</h3><form class="form" data-form="time">
            ${field('Hour', '<input name="hour" type="number" min="0" max="23" value="12">')}
            ${field('Minute', '<input name="minute" type="number" min="0" max="59" value="0">')}
            <button class="btn primary">Set time</button></form></div>` : ''}
        ${can('announce') ? `<div class="card"><h3>Announcement</h3><form class="form" data-form="announce" style="grid-template-columns:1fr auto">
            ${field('Message', '<input name="message" maxlength="300">')}<button class="btn primary">Announce</button></form></div>` : ''}
        ${can('stash') ? `<div class="card"><h3>Open a stash</h3><form class="form" data-form="stash" style="grid-template-columns:1fr auto">
            ${field('Stash name', '<input name="stash" maxlength="64" placeholder="policestash_ABC12345">')}<button class="btn primary">Open</button></form></div>` : ''}`;

    function vehicleList() {
        const q = S.vsearch.toLowerCase();
        const list = (S.data.vehicles || []).filter((v) => (!S.vcat || v.category === S.vcat) && (!q || `${v.model} ${v.label} ${v.brand || ''}`.toLowerCase().includes(q)));
        if (!list.length) return '<div class="empty">No vehicles</div>';
        return list.slice(0, 150).map((v) => `
            <div class="vrow"><div><strong>${esc(v.label)}</strong><small>${esc(v.brand || '')} · ${esc(v.model)}</small></div>
            <button class="btn small primary" data-spawn="${esc(v.model)}">Spawn</button></div>`).join('');
    }

    VIEWS.vehicles = () => {
        const cats = [...new Set((S.data.vehicles || []).map((v) => v.category).filter(Boolean))].sort();
        return `
        <h1>Vehicles</h1><p class="sub">Spawned on the server, with keys. Fix, delete and upgrade work on the vehicle you're in or the closest one.</p>
        <div class="card"><div class="btns">
            ${can('fixvehicle') ? '<button class="btn" data-act="fixvehicle">Fix</button>' : ''}
            ${can('maxmods') ? '<button class="btn" data-act="maxmods">Max upgrades</button>' : ''}
            ${can('deletevehicle') ? '<button class="btn danger" data-act="deletevehicle">Delete</button>' : ''}
        </div>
        ${can('ownvehicle') ? `<form class="form" data-form="ownvehicle" style="margin-top:10px">
            ${field('Owner ID (empty: you)', '<input name="target" type="number" min="1">')}
            <button class="btn primary">Save as owned</button></form>` : ''}
        </div>
        ${can('spawnvehicle') ? `<div class="card"><h3>Spawn</h3>
            <div class="form"><input class="search" id="vsearch" placeholder="Search" value="${esc(S.vsearch)}">
            <select class="search" id="vcat"><option value="">All categories</option>${options(cats, (c) => c, (c) => c, S.vcat)}</select></div>
            <div class="vlist" id="vlist">${vehicleList()}</div></div>` : ''}`;
    };
    VIEWS.vehicles.after = () => {
        const s = $('#vsearch'), c = $('#vcat');
        if (s) s.addEventListener('input', () => { S.vsearch = s.value; $('#vlist').innerHTML = vehicleList(); });
        if (c) c.addEventListener('change', () => { S.vcat = c.value; $('#vlist').innerHTML = vehicleList(); });
    };

    VIEWS.dev = () => `
        <h1>Developer</h1><p class="sub">Copied text goes to your clipboard.</p>
        <div class="card"><h3>Copy</h3><div class="btns">
            <button class="btn" data-dev="coords3">vector3</button><button class="btn" data-dev="coords4">vector4</button>
            <button class="btn" data-dev="heading">Heading</button><button class="btn" data-dev="entity">Entity you look at</button>
        </div></div>
        <div class="card"><h3>On screen</h3><div class="btns">
            <button class="btn" data-dev="coords">Coordinates</button><button class="btn" data-dev="entityview">Entity info</button>
        </div></div>`;

    // ══ players ══════════════════════════════════════════════════════════
    async function selectPlayer(id) {
        S.selected = id;
        S.details = null;
        render();
        S.details = await post('details', { id });
        if (S.view === 'players' && S.selected === id) $('#pdetail').innerHTML = playerDetail();
    }
    async function refreshPlayers() {
        const r = await post('players');
        if (r && r.players) S.data.players = r.players;
        if (S.view === 'players') $('#prows').innerHTML = playerList();
    }

    // ══ events ═══════════════════════════════════════════════════════════
    $('#adm').addEventListener('click', async (e) => {
        const t = e.target.closest('button');
        if (!t) return;
        if (t.dataset.close !== undefined) return post('close');
        if (t.dataset.nav) return go(t.dataset.nav);
        if (t.dataset.player) return selectPlayer(Number(t.dataset.player));
        if (t.dataset.refresh !== undefined) return refreshPlayers();
        if (t.dataset.toggle) {
            const res = await act(t.dataset.toggle);
            if (done(res)) { S.toggles[t.dataset.toggle] = !!res.state; render(); }
            return;
        }
        if (t.dataset.weather) return done(await act('weather', { weather: t.dataset.weather }), 'Weather changed');
        if (t.dataset.spawn) return done(await act('spawnvehicle', { model: t.dataset.spawn }), 'Vehicle spawned');
        if (t.dataset.dev) {
            const res = await post('dev', { what: t.dataset.dev });
            if (done(res) && typeof res.value === 'string') toast('Copied', true);
            return;
        }
        if (t.dataset.act) {
            const a = t.dataset.act;
            const data = { target: t.dataset.target ? Number(t.dataset.target) : undefined };
            if (a === 'kick' || a === 'ban' || a === 'warn') {
                const f = $('form[data-form="discipline"]');
                data.reason = f.reason.value;
                if (a === 'ban') data.length = Number(f.banlength.value);
            }
            if ((a === 'kick' || a === 'ban' || a === 'kill') && !confirmClick(t)) return;
            const res = await act(a, data);
            if (done(res, 'Done')) {
                if (['kick', 'ban'].includes(a)) { S.selected = null; S.details = null; await refreshPlayers(); render(); }
                else if (data.target && S.selected === data.target && S.view === 'players') selectPlayer(data.target);
            }
        }
    });

    // grade lists follow the chosen job / gang
    $('#adm').addEventListener('change', (e) => {
        const kind = e.target.dataset && e.target.dataset.grades;
        if (!kind) return;
        const list = (kind === 'job' ? S.data.jobs : S.data.gangs) || [];
        const group = list.find((j) => j.name === e.target.value) || {};
        $(`#${kind}Grades`).innerHTML = options(group.grades || [], (g) => g.grade, (g) => `${g.grade} · ${g.name}`);
    });

    $('#adm').addEventListener('submit', async (e) => {
        e.preventDefault();
        const form = e.target;
        const kind = form.dataset.form;
        const data = Object.fromEntries(new FormData(form).entries());
        const target = S.selected;
        let res;
        if (kind === 'giveitem') res = await act('giveitem', { target, item: data.item, amount: Number(data.amount) });
        else if (kind === 'givemoney') res = await act('givemoney', { target, kind: data.kind, amount: Number(data.amount) });
        else if (kind === 'setjob' || kind === 'setgang') res = await act(kind, { target, name: data.name, grade: Number(data.grade) });
        else if (kind === 'permissions') res = await act('permissions', { target, rank: data.rank });
        else if (kind === 'time') res = await act('time', { hour: Number(data.hour), minute: Number(data.minute) });
        else if (kind === 'announce') res = await act('announce', { message: data.message });
        else if (kind === 'stash') res = await act('stash', { stash: data.stash });
        else if (kind === 'ownvehicle') res = await act('ownvehicle', { target: data.target ? Number(data.target) : undefined });
        else return;
        if (done(res, 'Done') && target && ['giveitem', 'givemoney', 'setjob', 'setgang', 'permissions'].includes(kind)) selectPlayer(target);
    });

    // ══ messages from the client ═════════════════════════════════════════
    window.addEventListener('message', (e) => {
        const d = e.data || {};
        if (d.action === 'open') {
            S.data = d.data || {};
            S.toggles = Object.assign({}, S.data.toggles || {});
            if (!NAV.some((n) => n[0] === S.view && n[3]())) S.view = (NAV.find((n) => n[3]()) || NAV[1])[0];
            $('#adm').classList.remove('is-hidden');
            side();
            render();
            if (S.selected) selectPlayer(S.selected);
        } else if (d.action === 'close') {
            $('#adm').classList.add('is-hidden');
        } else if (d.action === 'copy' && typeof d.text === 'string') {
            copy(d.text);
        }
    });
    window.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && !$('#adm').classList.contains('is-hidden')) post('close');
    });

    if (IN_GAME) {
        fetch(`https://${GetParentResourceName()}/vantaAccent`, { method: 'POST', body: '{}' })
            .then((r) => r.json())
            .then((d) => { if (d && /^#[0-9a-f]{3,8}$/i.test(d.accent || '')) document.documentElement.style.setProperty('--v-accent', d.accent); })
            .catch(() => {});
    }

    // ══ browser preview: sample data ═════════════════════════════════════
    if (!IN_GAME) {
        document.body.style.background = 'linear-gradient(180deg, #374151, #111827)';
        const all = ['open', 'details', 'kick', 'warn', 'ban', 'permaban', 'revive', 'heal', 'kill', 'freeze', 'spectate', 'bring', 'goto', 'intovehicle',
            'giveitem', 'givemoney', 'setjob', 'setgang', 'inventory', 'clothing', 'permissions', 'noclip', 'invisible', 'godmode', 'names', 'blips',
            'weather', 'time', 'stash', 'announce', 'spawnvehicle', 'deletevehicle', 'fixvehicle', 'maxmods', 'ownvehicle', 'devtools'];
        const allowed = Object.fromEntries(all.map((a) => [a, true]));
        const players = [
            { id: 1, name: 'jordan_v', character: 'Jordan Vale', citizenid: 'ABC12345', job: 'Police', rank: 'god' },
            { id: 4, name: 'samc', character: 'Sam Cruz', citizenid: 'QWE98765', job: 'EMS' },
            { id: 7, name: '<img src=x onerror=alert(1)>', character: '<b>Not bold</b>', citizenid: 'ZZZ00001', job: 'Unemployed' },
        ];
        const payload = {
            me: { id: 1, rank: 'god' }, allowed, toggles: { names: true }, players,
            banLengths: [{ label: '1 hour' }, { label: '1 day' }, { label: '1 week' }, { label: 'Permanent', permanent: true }],
            ranks: ['user', 'mod', 'admin', 'god'], moneyTypes: ['cash', 'bank'],
            weathers: ['EXTRASUNNY', 'CLEAR', 'CLOUDS', 'RAIN', 'THUNDER', 'FOGGY', 'SNOW', 'XMAS'],
            jobs: [{ name: 'police', label: 'Law Enforcement', grades: [{ grade: 0, name: 'Recruit' }, { grade: 1, name: 'Officer' }, { grade: 4, name: 'Chief' }] },
                { name: 'unemployed', label: 'Civilian', grades: [{ grade: 0, name: 'Freelancer' }] }],
            gangs: [{ name: 'none', label: 'No Gang', grades: [{ grade: 0, name: 'Unaffiliated' }] }, { name: 'ballas', label: 'Ballas', grades: [{ grade: 0, name: 'Recruit' }, { grade: 3, name: 'Boss' }] }],
            items: [{ name: 'water_bottle', label: 'Bottle of Water' }, { name: 'lockpick', label: 'Lockpick' }, { name: 'weapon_pistol', label: 'Walther P99' }],
            vehicles: [{ model: 'sultan', label: 'Sultan', brand: 'Karin', category: 'sports' }, { model: 'asbo', label: 'Asbo', brand: 'Maxwell', category: 'compacts' },
                { model: 'police', label: 'Police Cruiser', brand: 'Vapid', category: 'emergency' }],
        };
        let frozen = false;
        window.AdminPreview = (event, data) => {
            if (event === 'close') return {};
            if (event === 'players') return { players };
            if (event === 'details') {
                const p = players.find((x) => x.id === data.id) || players[0];
                return { id: p.id, name: p.name, character: p.character, citizenid: p.citizenid, rank: p.rank || 'user', frozen,
                    money: { cash: 840, bank: 24850 }, job: { label: p.job, grade: 'Officer', onduty: true }, gang: { label: 'No Gang', grade: 'Unaffiliated' }, warnings: 1 };
            }
            if (event === 'dev') return { ok: true, value: data.what === 'coords' ? true : 'vector3(215.76, -810.12, 30.73)' };
            if (event === 'action') {
                const a = data.action;
                if (a === 'freeze') { frozen = !frozen; return { ok: true, state: frozen }; }
                if (['noclip', 'invisible', 'godmode', 'names', 'blips'].includes(a)) return { ok: true, state: !S.toggles[a] };
                if (data.data && data.data.target === 1 && ['kick', 'ban', 'kill'].includes(a)) return { error: 'protected', message: 'That player is staff of a higher or equal rank' };
                return { ok: true };
            }
            return {};
        };
        window.postMessage({ action: 'open', data: payload }, '*');
        // ?player opens a player's actions, ?vehicles / ?server / ?self / ?dev open those pages
        const q = location.search.slice(1);
        setTimeout(() => { if (q === 'player') selectPlayer(4); else if (['vehicles', 'server', 'self', 'dev'].includes(q)) go(q); }, 50);
    }
})();
