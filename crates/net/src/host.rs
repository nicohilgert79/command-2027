// SPDX-License-Identifier: GPL-3.0-or-later
//! Die Entscheidungen des Gastgebers. Kennt weder Netz noch Uhr: Nachrichten und Zeit kommen von außen, was
//! zu verschicken ist, liegt danach bereit.

use std::collections::{BTreeMap, VecDeque};
use std::sync::Arc;
use std::time::Duration;

use rts_sim::{
    Change, Difficulty, Opponent, PlayerCommand, PlayerId, Setup, TICKS_PER_SECOND, Turn,
};

use crate::protocol::{
    ClientId, Key, LONGEST_CHAT, LONGEST_NAME, MOST_PEOPLE, Person, Reason, Standing, TOPICS,
    ToGuest, ToHost, encode, tidy,
};

/// So lange wartet die Partie auf jemanden, dessen Verbindung abbrach.
pub const PATIENCE: Duration = Duration::from_secs(60);
/// So lange darf das Laden dauern.
const LOADING_TIME: Duration = Duration::from_secs(120);
/// So viele Ticks darf der langsamste Rechner zurückliegen. Dann warten die anderen.
pub const MOST_BEHIND: u32 = 45;
/// Höchstens so weit liegt zurück, wer seinen Platz wieder übernimmt.
const CLOSE_BEHIND: u32 = 15;
/// So viele Prüfsummen des Gastgebers bleiben zum Vergleich.
const KEPT_HASHES: usize = 16;
/// Kürzere Hänger bekommt niemand gemeldet.
const NOTICEABLE: Duration = Duration::from_millis(800);
/// So viele Züge bleiben für jemanden aufgehoben, der einen Spielstand bekommt.
const KEPT_TURNS: usize = 4 * MOST_BEHIND as usize;
/// Wer sich so lange nicht meldet, ist nicht mehr da.
pub const SILENCE: Duration = Duration::from_secs(12);
const PING_PAUSE: Duration = Duration::from_secs(2);
/// Nach so vielen Abweichungen hilft auch kein neuer Spielstand mehr.
const MOST_DEVIATIONS: u32 = 4;
/// So viele Nachrichten darf jeder in einem Zug von zehn Sekunden schreiben oder markieren.
const CHATTER: u32 = 12;
const CHATTER_TIME: Duration = Duration::from_secs(10);
/// Er übernimmt, wenn jemand nicht mehr da ist.
const DEPUTY: Difficulty = Difficulty::Medium;
const TEMPOS: std::ops::RangeInclusive<u16> = 50..=200;

struct Guest {
    name: String,
    key: Key,
    is_here: bool,
    delay: Duration,
    heard: Duration,
    /// Gerechnete Ticks
    done: u32,
    /// Hat er die Partie aufgebaut?
    is_ready: bool,
    /// Wartet auf einen Spielstand.
    wants_state: bool,
    deviations: u32,
    chatter: (Duration, u32),
}

struct Match {
    setup: Setup,
    seats: Vec<(ClientId, PlayerId)>,
    began: Duration,
    /// Nächster zu verteilender Zug
    next: u32,
    /// Was noch nicht verteilt ist
    turn: Turn,
    recent: VecDeque<(u32, Turn)>,
    /// Bruchteil des nächsten Ticks, der schon vergangen ist
    progress: f64,
    tempo: u16,
    paused_by: Option<ClientId>,
    missing: BTreeMap<ClientId, Duration>,
    /// Wen der Computer vertritt
    replaced: Vec<ClientId>,
    /// Prüfsummen des Gastgebers und die der anderen, bis die des Gastgebers da ist
    hashes: BTreeMap<u32, u64>,
    unchecked: Vec<(ClientId, u32, u64)>,
    state_wanted: bool,
    stalled: Duration,
}

/// Nachricht für jemanden. Danach wird vielleicht die Verbindung getrennt.
pub struct Outgoing {
    pub to: ClientId,
    pub content: Arc<Vec<u8>>,
    pub is_last: bool,
}

pub struct Host {
    guests: BTreeMap<ClientId, Guest>,
    next_id: u32,
    now: Duration,
    next_ping: Duration,
    pinged: (u32, Duration),
    shared: BTreeMap<u8, Vec<u8>>,
    game: Option<Match>,
    fingerprint: u64,
    standing: Standing,
    outbox: Vec<Outgoing>,
    is_closed: bool,
}

impl Host {
    /// `name` und `key` gehören dem Spieler an diesem Rechner.
    pub fn new(fingerprint: u64, name: &str, key: Key) -> Self {
        let mut host = Self {
            guests: BTreeMap::new(),
            next_id: 1,
            now: Duration::ZERO,
            next_ping: Duration::ZERO,
            pinged: (0, Duration::ZERO),
            shared: BTreeMap::new(),
            game: None,
            fingerprint,
            standing: Standing::default(),
            outbox: Vec::new(),
            is_closed: false,
        };
        host.welcome(ClientId::HOST, name, key);
        host
    }

    /// Neue Kennung für eine Verbindung, die sich noch vorstellen muss
    pub fn next_id(&mut self) -> ClientId {
        self.next_id += 1;
        ClientId(self.next_id - 1)
    }

    pub fn take_outbox(&mut self) -> Vec<Outgoing> {
        std::mem::take(&mut self.outbox)
    }

    pub fn is_closed(&self) -> bool {
        self.is_closed
    }

    pub fn is_playing(&self) -> bool {
        self.game.is_some()
    }

    /// Wie viele Menschen dabei sind
    pub fn crowd(&self) -> usize {
        self.guests.values().filter(|g| g.is_here).count()
    }

    pub fn shared(&self, topic: u8) -> Option<&[u8]> {
        self.shared.get(&topic).map(Vec::as_slice)
    }

    /// So lange passiert nichts, wenn niemand etwas schickt.
    pub fn rest(&self) -> Duration {
        let ping = self.next_ping.saturating_sub(self.now);
        let game = self.game.as_ref().filter(|_| self.standing.is_running());
        let turn = game.map(|game| Duration::from_secs_f64((1.0 - game.progress) / game.pace()));
        turn.unwrap_or(ping).min(ping).max(Duration::from_millis(1))
    }

    /// Bringt die Uhr auf diesen Stand.
    pub fn advance(&mut self, now: Duration) {
        let passed = now.saturating_sub(self.now);
        self.now = now;
        if now >= self.next_ping {
            self.next_ping = now + PING_PAUSE;
            self.pinged = (self.pinged.0 + 1, now);
            self.tell_all(&ToGuest::Ping(self.pinged.0));
            self.tell_people();
        }
        let silent = self.guests.iter().skip(1);
        let silent = silent.filter(|(_, g)| g.is_here && now > g.heard + SILENCE);
        for id in silent.map(|(id, _)| *id).collect::<Vec<_>>() {
            self.lose(id);
        }
        self.stop_waiting();
        self.issue(passed);
        self.tell_standing();
    }

    /// Wer sich so vorstellt, gehört dazu oder bekommt eine Absage. Liefert seine Kennung: Wer
    /// zurückkommt, behält die alte.
    pub fn greet(&mut self, stranger: ClientId, message: &ToHost) -> Option<ClientId> {
        let ToHost::Hello {
            fingerprint,
            name,
            key,
        } = message
        else {
            return None;
        };
        let known = key.and_then(|key| self.guests.iter().find(|(_, g)| g.key == key));
        let known = known.map(|(id, _)| *id).filter(|id| *id != ClientId::HOST);
        let reason = if *fingerprint != self.fingerprint {
            Some(Reason::OtherVersion)
        } else if known.is_some() {
            None
        } else if self.game.is_some() {
            Some(Reason::Running)
        } else if self.guests.len() >= MOST_PEOPLE {
            Some(Reason::Full)
        } else {
            None
        };
        if let Some(reason) = reason {
            self.outbox.push(Outgoing {
                to: stranger,
                content: Arc::new(encode(&ToGuest::Refused(reason))),
                is_last: true,
            });
            return None;
        }
        let id = known.unwrap_or(stranger);
        self.welcome(id, name, key.unwrap_or_else(new_key));
        Some(id)
    }

    fn welcome(&mut self, id: ClientId, name: &str, key: Key) {
        let guest = self.guests.get(&id);
        let (key, name) = match guest {
            Some(guest) => (guest.key, guest.name.clone()),
            None => (key, self.free_name(name)),
        };
        let guest = Guest {
            name,
            key,
            is_here: true,
            delay: Duration::ZERO,
            heard: self.now,
            done: 0,
            is_ready: false,
            wants_state: self.game.is_some(),
            deviations: 0,
            chatter: (self.now, 0),
        };
        self.guests.insert(id, guest);
        self.tell(id, &ToGuest::Welcome { you: id, key });
        for (topic, content) in self.shared.clone() {
            self.tell(id, &ToGuest::Shared { topic, content });
        }
        self.tell_people();
        // Ändert sich nichts, erführe er es sonst nie, vor allem nicht das Tempo.
        self.tell(id, &ToGuest::Standing(self.standing.clone()));
        if self.game.is_some() {
            self.want_state();
        }
    }

    /// Zweimal derselbe Name wäre verwirrend.
    fn free_name(&self, wanted: &str) -> String {
        let wanted = tidy(wanted, LONGEST_NAME);
        let wanted = if wanted.is_empty() {
            "Spieler".into()
        } else {
            wanted
        };
        let is_free = |name: &String| self.guests.values().all(|g| g.name != *name);
        let others = (2..).map(|number| format!("{wanted} {number}"));
        let mut names = std::iter::once(wanted.clone()).chain(others);
        names.find(is_free).unwrap_or(wanted)
    }

    /// Die Verbindung ist abgebrochen.
    pub fn lose(&mut self, id: ClientId) {
        let Some(guest) = self.guests.get_mut(&id).filter(|g| g.is_here) else {
            return;
        };
        guest.is_here = false;
        guest.is_ready = false;
        if id == ClientId::HOST {
            self.close();
            return;
        }
        match &mut self.game {
            Some(game) if !game.replaced.contains(&id) => {
                game.missing.insert(id, self.now + PATIENCE);
            }
            Some(_) => {}
            None => {
                self.guests.remove(&id);
            }
        }
        self.tell_people();
        self.tell_standing();
    }

    /// Schickt alle nach Hause.
    pub fn close(&mut self) {
        let ids: Vec<ClientId> = self.guests.keys().copied().collect();
        for id in ids {
            self.dismiss(id, Reason::Closed);
        }
        self.is_closed = true;
    }

    fn dismiss(&mut self, id: ClientId, reason: Reason) {
        if self.guests.get(&id).is_some_and(|g| g.is_here) {
            self.outbox.push(Outgoing {
                to: id,
                content: Arc::new(encode(&ToGuest::Refused(reason))),
                is_last: true,
            });
        }
    }

    pub fn hear(&mut self, from: ClientId, message: ToHost) {
        let Some(guest) = self.guests.get_mut(&from).filter(|g| g.is_here) else {
            return;
        };
        guest.heard = self.now;
        let is_host = from == ClientId::HOST;
        match message {
            ToHost::Hello { .. } => {}
            ToHost::Pong(number) if number == self.pinged.0 => {
                guest.delay = self.now.saturating_sub(self.pinged.1);
            }
            ToHost::Pong(_) => {}
            ToHost::Share { topic, content } if is_host && topic < TOPICS => {
                let message = ToGuest::Shared {
                    topic,
                    content: content.clone(),
                };
                self.shared.insert(topic, content);
                self.tell_guests(&message);
            }
            ToHost::Wish(content) if self.game.is_none() => {
                self.tell(ClientId::HOST, &ToGuest::Wish { from, content });
            }
            ToHost::Remove(id) if is_host && id != ClientId::HOST => {
                self.dismiss(id, Reason::Removed);
                self.part(id);
            }
            ToHost::Start { setup, seats } if is_host && self.game.is_none() => {
                self.begin(setup, seats);
            }
            ToHost::Loaded => {
                guest.is_ready = true;
                self.settle(from);
            }
            ToHost::Order(command) => {
                if let Some(game) = &mut self.game
                    && let Some(player) = game.player_of(from)
                    && !game.replaced.contains(&from)
                {
                    game.turn.commands.push(PlayerCommand { player, command });
                }
            }
            ToHost::Done { tick, hash } => self.count(from, tick, hash),
            ToHost::State { tick, content } if is_host => self.hand_out(tick, &content),
            ToHost::Pause(on) => {
                if let Some(game) = &mut self.game {
                    game.paused_by = on.then_some(from);
                }
            }
            ToHost::Tempo(tempo) if is_host => {
                if let Some(game) = &mut self.game {
                    game.tempo = tempo.clamp(*TEMPOS.start(), *TEMPOS.end());
                }
            }
            ToHost::Replace(id) if is_host && id != ClientId::HOST => self.replace(id),
            ToHost::Reopen if is_host => self.reopen(),
            ToHost::Chat { allies, text } => {
                let text = tidy(&text, LONGEST_CHAT);
                if !text.is_empty() && self.may_chat(from) {
                    let message = ToGuest::Chat { from, allies, text };
                    self.tell_some(from, allies, &message);
                }
            }
            ToHost::Mark(at) if self.may_chat(from) => {
                self.tell_some(from, true, &ToGuest::Mark { from, at });
            }
            ToHost::Leave if is_host => self.close(),
            ToHost::Leave => self.part(from),
            // Das darf nur der Gastgeber, oder es passt gerade nicht.
            _ => {}
        }
        self.tell_standing();
    }

    /// Jemand geht und kommt nicht wieder.
    fn part(&mut self, id: ClientId) {
        if self.game.is_some() {
            self.replace(id);
        }
        self.guests.remove(&id);
        self.tell_people();
    }

    fn begin(&mut self, setup: Setup, seats: Vec<(ClientId, PlayerId)>) {
        let players = setup.scenario.players.len();
        let is_known = |(id, player): &(ClientId, PlayerId)| {
            self.guests.contains_key(id) && usize::from(player.0) < players
        };
        let seats: Vec<_> = seats.into_iter().filter(is_known).collect();
        for guest in self.guests.values_mut() {
            guest.done = 0;
            guest.is_ready = false;
            guest.wants_state = false;
            guest.deviations = 0;
        }
        self.tell_all(&ToGuest::Start {
            setup: setup.clone(),
            seats: seats.clone(),
        });
        self.game = Some(Match {
            setup,
            seats,
            began: self.now,
            next: 0,
            turn: Turn::default(),
            recent: VecDeque::new(),
            progress: 0.0,
            tempo: 100,
            paused_by: None,
            missing: BTreeMap::new(),
            replaced: Vec::new(),
            hashes: BTreeMap::new(),
            unchecked: Vec::new(),
            state_wanted: false,
            stalled: Duration::ZERO,
        });
    }

    fn reopen(&mut self) {
        if self.game.take().is_none() {
            return;
        }
        self.guests.retain(|_, guest| guest.is_here);
        self.tell_all(&ToGuest::Reopened);
        self.tell_people();
    }

    /// Verteilt die Züge für die vergangene Zeit.
    fn issue(&mut self, passed: Duration) {
        let is_running = self.find_standing().is_running();
        let Some(game) = &mut self.game else { return };
        if !is_running {
            // Was in der Pause befohlen wird, gilt sofort danach.
            game.progress = 0.0;
            game.stalled = Duration::ZERO;
            return;
        }
        // Ein Aussetzer dieses Rechners wird nicht nachgeholt.
        let passed_ticks = passed.as_secs_f64().min(0.5) * game.pace();
        game.progress += passed_ticks;
        let playing = self.guests.iter();
        let playing = playing.filter(|(id, g)| g.is_here && !game.replaced.contains(id));
        let slowest = playing.map(|(_, g)| g.done).min().unwrap_or(game.next);
        let mut ready = Vec::new();
        while game.progress >= 1.0 {
            if game.next >= slowest + MOST_BEHIND {
                game.progress = 1.0;
                game.stalled += passed;
                break;
            }
            game.progress -= 1.0;
            game.stalled = Duration::ZERO;
            let turn = std::mem::take(&mut game.turn);
            ready.push((game.next, turn.clone()));
            game.recent.push_back((game.next, turn));
            if game.recent.len() > KEPT_TURNS {
                game.recent.pop_front();
            }
            game.next += 1;
        }
        for (tick, turn) in ready {
            self.tell_players(&ToGuest::Turn { tick, turn });
        }
    }

    /// Vermerkt, wie weit jemand gerechnet hat, und vergleicht seine Prüfsumme mit der des Gastgebers.
    fn count(&mut self, from: ClientId, tick: u32, hash: Option<u64>) {
        let (Some(game), Some(guest)) = (&mut self.game, self.guests.get_mut(&from)) else {
            return;
        };
        if !guest.is_ready || tick > game.next {
            return;
        }
        guest.done = guest.done.max(tick);
        let mut deviants = Vec::new();
        if let Some(hash) = hash {
            if from == ClientId::HOST {
                game.hashes.insert(tick, hash);
                while game.hashes.len() > KEPT_HASHES {
                    game.hashes.pop_first();
                }
                let waiting = game.unchecked.iter().filter(|(_, at, _)| *at == tick);
                deviants.extend(waiting.filter(|w| w.2 != hash).map(|w| w.0));
                game.unchecked.retain(|(_, at, _)| *at > tick);
            } else if let Some(right) = game.hashes.get(&tick) {
                deviants.extend((*right != hash).then_some(from));
            } else {
                game.unchecked.push((from, tick, hash));
            }
        }
        for id in deviants {
            self.correct(id);
        }
        self.settle(from);
    }

    /// Dieser Rechner kam zu einem anderen Ergebnis und bekommt den Stand des Gastgebers.
    fn correct(&mut self, id: ClientId) {
        let Some(guest) = self.guests.get_mut(&id).filter(|g| g.is_ready) else {
            return;
        };
        guest.deviations += 1;
        if guest.deviations > MOST_DEVIATIONS {
            self.dismiss(id, Reason::Deviates);
            self.part(id);
            return;
        }
        guest.is_ready = false;
        guest.wants_state = true;
        if let Some(game) = &mut self.game {
            game.unchecked.retain(|(who, ..)| *who != id);
            game.began = self.now;
        }
        self.want_state();
    }

    fn want_state(&mut self) {
        if let Some(game) = self.game.as_mut().filter(|g| !g.state_wanted) {
            game.state_wanted = true;
            self.tell(ClientId::HOST, &ToGuest::StateWanted);
        }
    }

    /// Der Stand vor diesem Tick geht an alle, die auf einen warten, und dazu alle Züge seitdem.
    fn hand_out(&mut self, tick: u32, content: &[u8]) {
        let Some(game) = &mut self.game else { return };
        game.state_wanted = false;
        let waiting = self.guests.iter_mut();
        let waiting = waiting.filter(|(_, g)| g.is_here && g.wants_state);
        let oldest = game.recent.front().map_or(game.next, |(tick, _)| *tick);
        if tick < oldest || tick > game.next {
            if waiting.count() > 0 {
                self.want_state();
            }
            return;
        }
        let mut ids = Vec::new();
        for (id, guest) in waiting {
            guest.wants_state = false;
            guest.is_ready = false;
            guest.done = tick;
            ids.push(*id);
        }
        game.began = self.now;
        let seats = game.seats.clone();
        let turns: Vec<_> = game.recent.iter().filter(|(at, _)| *at >= tick).collect();
        let turns = turns.into_iter().cloned();
        let turns: Vec<ToGuest> = turns
            .map(|(tick, turn)| ToGuest::Turn { tick, turn })
            .collect();
        let content = content.to_vec();
        self.tell_these(&ids, &ToGuest::Resume { content, seats });
        for turn in turns {
            self.tell_these(&ids, &turn);
        }
    }

    /// Hat jemand geladen und aufgeholt, gibt der Computer ihm seinen Platz zurück.
    fn settle(&mut self, id: ClientId) {
        let (Some(game), Some(guest)) = (&mut self.game, self.guests.get(&id)) else {
            return;
        };
        if !guest.is_ready {
            return;
        }
        game.missing.remove(&id);
        if game.replaced.contains(&id) && guest.done + CLOSE_BEHIND >= game.next {
            game.replaced.retain(|other| *other != id);
            if let Some(player) = game.player_of(id) {
                game.turn.changes.push(Change::Computer(player, None));
            }
        }
    }

    /// Wer zu lange fehlt oder lädt, den vertritt der Computer.
    fn stop_waiting(&mut self) {
        let Some(game) = &self.game else { return };
        let missing = game.missing.iter().filter(|(_, until)| self.now >= **until);
        let mut overdue: Vec<ClientId> = missing.map(|(id, _)| *id).collect();
        if self.now > game.began + LOADING_TIME {
            overdue.extend(self.find_standing().loading);
        }
        for id in overdue.into_iter().filter(|id| *id != ClientId::HOST) {
            self.replace(id);
        }
    }

    fn replace(&mut self, id: ClientId) {
        let Some(game) = &mut self.game else { return };
        game.missing.remove(&id);
        if let Some(player) = game.player_of(id).filter(|_| !game.replaced.contains(&id)) {
            game.replaced.push(id);
            let deputy = Some(Opponent::from(DEPUTY));
            game.turn.changes.push(Change::Computer(player, deputy));
        }
        if game.paused_by == Some(id) {
            game.paused_by = None;
        }
    }

    fn find_standing(&self) -> Standing {
        let Some(game) = &self.game else {
            return Standing::default();
        };
        let playing = self.guests.iter();
        let playing = playing.filter(|(id, g)| g.is_here && !game.replaced.contains(id));
        let playing: Vec<_> = playing.collect();
        let loading = playing.iter().filter(|(_, g)| !g.is_ready);
        let left = |until: Duration| until.saturating_sub(self.now).as_secs_f64().ceil() as u16;
        let slowest = playing.iter().min_by_key(|(_, g)| g.done);
        Standing {
            tempo: game.tempo,
            paused_by: game.paused_by,
            loading: loading.map(|(id, _)| **id).collect(),
            missing: game.missing.iter().map(|(id, u)| (*id, left(*u))).collect(),
            slow: slowest
                .filter(|_| game.stalled > NOTICEABLE)
                .map(|(id, _)| **id),
        }
    }

    /// Schützt die anderen vor jemandem, der pausenlos schreibt.
    fn may_chat(&mut self, id: ClientId) -> bool {
        let Some(guest) = self.guests.get_mut(&id) else {
            return false;
        };
        if self.now >= guest.chatter.0 + CHATTER_TIME {
            guest.chatter = (self.now, 0);
        }
        guest.chatter.1 += 1;
        guest.chatter.1 <= CHATTER
    }

    // --- Verschicken ---

    fn tell(&mut self, to: ClientId, message: &ToGuest) {
        self.tell_these(&[to], message);
    }

    fn tell_all(&mut self, message: &ToGuest) {
        let ids: Vec<ClientId> = self.guests.keys().copied().collect();
        self.tell_these(&ids, message);
    }

    fn tell_guests(&mut self, message: &ToGuest) {
        let ids = self.guests.keys().copied();
        let ids: Vec<ClientId> = ids.filter(|id| *id != ClientId::HOST).collect();
        self.tell_these(&ids, message);
    }

    /// Allen, oder nur den Verbündeten und ihm selbst. Vor der Partie gibt es noch keine.
    fn tell_some(&mut self, from: ClientId, allies: bool, message: &ToGuest) {
        let ids = self.guests.keys().copied();
        let is_meant = |id: &ClientId| match &self.game {
            Some(game) if allies => game.are_allied(from, *id),
            _ => true,
        };
        let ids: Vec<ClientId> = ids.filter(is_meant).collect();
        self.tell_these(&ids, message);
    }

    /// Wer alle Züge bekommt. Wer auf einen Stand wartet, bekommt die bisherigen mit ihm.
    fn tell_players(&mut self, message: &ToGuest) {
        let ids = self.guests.iter().filter(|(_, g)| !g.wants_state);
        let ids: Vec<ClientId> = ids.map(|(id, _)| *id).collect();
        self.tell_these(&ids, message);
    }

    fn tell_these(&mut self, ids: &[ClientId], message: &ToGuest) {
        let content = Arc::new(encode(message));
        for id in ids {
            if self.guests.get(id).is_some_and(|g| g.is_here) {
                self.outbox.push(Outgoing {
                    to: *id,
                    content: content.clone(),
                    is_last: false,
                });
            }
        }
    }

    fn tell_people(&mut self) {
        let people = self.guests.iter().map(|(id, guest)| Person {
            id: *id,
            name: guest.name.clone(),
            is_here: guest.is_here,
            delay: guest.delay.as_millis() as u32,
        });
        self.tell_all(&ToGuest::People(people.collect()));
    }

    fn tell_standing(&mut self) {
        let standing = self.find_standing();
        if standing != self.standing {
            self.standing = standing.clone();
            self.tell_all(&ToGuest::Standing(standing));
        }
    }
}

impl Match {
    /// Ticks je Sekunde
    fn pace(&self) -> f64 {
        f64::from(TICKS_PER_SECOND) * f64::from(self.tempo) / 100.0
    }

    fn player_of(&self, id: ClientId) -> Option<PlayerId> {
        let seat = self.seats.iter().find(|(who, _)| *who == id);
        seat.map(|(_, player)| *player)
    }

    fn are_allied(&self, a: ClientId, b: ClientId) -> bool {
        let team = |id| {
            let player = self.player_of(id)?;
            let teams = &self.setup.scenario.teams;
            teams.get(usize::from(player.0)).copied().filter(|t| *t > 0)
        };
        a == b || team(a).is_some() && team(a) == team(b)
    }
}

/// Neuer Ausweis für einen Gast. Der Zufall dafür kommt vom Betriebssystem.
pub fn new_key() -> Key {
    use std::hash::{BuildHasher, RandomState};
    [0_u8, 1].map(|part| RandomState::new().hash_one(part))
}
