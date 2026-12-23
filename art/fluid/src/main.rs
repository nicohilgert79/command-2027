// SPDX-License-Identifier: GPL-3.0-or-later
//! Gassimulation für Explosionen, Rauch, Staub und Flammen.
//!
//! Rechnet eine Szene auf einem dreidimensionalen Gitter und schreibt 64 Ansichten von der Seite
//! als rohe RGBA-Bilder hintereinander: Rot ist beleuchteter Rauch, Grün die Glut, Blau der Rauch
//! im Gegenlicht, Alpha die Deckkraft. `art/blasts.py` packt sie zu Bildtafeln.
//!
//! Aufruf: fluid SZENE GITTER ZIEL      (Szenen: fireball, puff, dirt, flame)

use std::io::Write;

const FRAMES: usize = 64;
const PRESSURE_STEPS: usize = 36;

#[derive(Clone, Copy, PartialEq)]
enum Scene {
    Fireball,
    Puff,
    Dirt,
    Flame,
}

struct Settings {
    /// Rechenschritte je Bild und vor dem ersten Bild
    steps: usize,
    warm_up: usize,
    buoyancy: f32,
    weight: f32,
    swirl: f32,
    smoke_fade: f32,
    cooling: f32,
    thickness: f32,
    drag: f32,
}

type Field = Vec<f32>;

struct Gas {
    n: usize,
    u: Field,
    v: Field,
    w: Field,
    smoke: Field,
    heat: Field,
    fuel: Field,
    pressure: Field,
}

/// Rechnet jede Schicht des Gitters in einem eigenen Faden.
fn each<F: Fn(usize, usize, usize) -> f32 + Sync>(n: usize, out: &mut [f32], f: F) {
    let threads = std::thread::available_parallelism().map_or(4, |t| t.get().saturating_sub(2).max(1));
    let slab = n.div_ceil(threads);
    std::thread::scope(|scope| {
        for (part, chunk) in out.chunks_mut(slab * n * n).enumerate() {
            let f = &f;
            scope.spawn(move || {
                for (i, value) in chunk.iter_mut().enumerate() {
                    let z = part * slab + i / (n * n);
                    *value = f(i % n, i / n % n, z);
                }
            });
        }
    });
}

fn sample(field: &[f32], n: usize, x: f32, y: f32, z: f32) -> f32 {
    let limit = n as f32 - 1.001;
    let (x, y, z) = (x.clamp(0.0, limit), y.clamp(0.0, limit), z.clamp(0.0, limit));
    let (i, j, k) = (x as usize, y as usize, z as usize);
    let (a, b, c) = (x - i as f32, y - j as f32, z - k as f32);
    let at = |di: usize, dj: usize, dk: usize| field[((k + dk) * n + j + dj) * n + i + di];
    let row = |dj, dk| at(0, dj, dk) * (1.0 - a) + at(1, dj, dk) * a;
    let plane = |dk| row(0, dk) * (1.0 - b) + row(1, dk) * b;
    plane(0) * (1.0 - c) + plane(1) * c
}

/// Glattes Zufallsrauschen aus einem Gitter von Zufallszahlen.
fn noise(x: f32, y: f32, z: f32, seed: u32) -> f32 {
    let hash = |i: i32, j: i32, k: i32| {
        let mut h = (i as u32).wrapping_mul(0x9E37_79B1)
            ^ (j as u32).wrapping_mul(0x85EB_CA77)
            ^ (k as u32).wrapping_mul(0xC2B2_AE3D)
            ^ seed.wrapping_mul(0x27D4_EB2F);
        h = (h ^ (h >> 15)).wrapping_mul(0x2C1B_3C6D);
        h = (h ^ (h >> 12)).wrapping_mul(0x297A_2D39);
        ((h ^ (h >> 15)) & 0xFFFF) as f32 / 65535.0
    };
    let (i, j, k) = (x.floor(), y.floor(), z.floor());
    let ease = |t: f32| t * t * (3.0 - 2.0 * t);
    let (a, b, c) = (ease(x - i), ease(y - j), ease(z - k));
    let (i, j, k) = (i as i32, j as i32, k as i32);
    let row = |dj, dk| hash(i, j + dj, k + dk) * (1.0 - a) + hash(i + 1, j + dj, k + dk) * a;
    let plane = |dk| row(0, dk) * (1.0 - b) + row(1, dk) * b;
    plane(0) * (1.0 - c) + plane(1) * c
}

fn layered(x: f32, y: f32, z: f32, seed: u32) -> f32 {
    (0..4).map(|o| {
        let s = (1 << o) as f32;
        (noise(x * s, y * s, z * s, seed + o) - 0.5) / s
    }).sum::<f32>()
}

impl Gas {
    fn new(n: usize) -> Self {
        let empty = || vec![0.0; n * n * n];
        Self {
            n, u: empty(), v: empty(), w: empty(), smoke: empty(), heat: empty(), fuel: empty(),
            pressure: empty(),
        }
    }

    /// Verschiebt ein Feld mit der Strömung. Hin- und zurückgerechnet bleibt es scharf (MacCormack).
    fn advect(&self, field: &Field, sharp: bool) -> Field {
        let n = self.n;
        let (u, v, w) = (&self.u, &self.v, &self.w);
        let mut there = vec![0.0; field.len()];
        each(n, &mut there, |x, y, z| {
            let i = (z * n + y) * n + x;
            sample(field, n, x as f32 - u[i], y as f32 - v[i], z as f32 - w[i])
        });
        if !sharp {
            return there;
        }
        let mut result = vec![0.0; field.len()];
        each(n, &mut result, |x, y, z| {
            let i = (z * n + y) * n + x;
            let back = sample(&there, n, x as f32 + u[i], y as f32 + v[i], z as f32 + w[i]);
            let better = there[i] + 0.5 * (field[i] - back);
            // Nicht über die Werte hinaus, aus denen gemischt wurde
            let (px, py, pz) = (x as f32 - u[i], y as f32 - v[i], z as f32 - w[i]);
            let limit = n as f32 - 1.001;
            let (a, b, c) = (px.clamp(0.0, limit) as usize, py.clamp(0.0, limit) as usize, pz.clamp(0.0, limit) as usize);
            let (mut low, mut high) = (f32::MAX, f32::MIN);
            for d in 0..8 {
                let value = field[((c + (d >> 2)) * n + b + ((d >> 1) & 1)) * n + a + (d & 1)];
                low = low.min(value);
                high = high.max(value);
            }
            better.clamp(low, high)
        });
        result
    }

    /// Macht die Strömung quellfrei, abgesehen von `source`, wo sich Gas ausdehnt.
    fn project(&mut self, source: &Field, ground: bool) {
        let n = self.n;
        let index = |x: usize, y: usize, z: usize| (z * n + y) * n + x;
        let (u, v, w) = (&self.u, &self.v, &self.w);
        let mut divergence = vec![0.0; n * n * n];
        each(n, &mut divergence, |x, y, z| {
            if x == 0 || y == 0 || z == 0 || x == n - 1 || y == n - 1 || z == n - 1 {
                return 0.0;
            }
            0.5 * (u[index(x + 1, y, z)] - u[index(x - 1, y, z)] + v[index(x, y + 1, z)]
                - v[index(x, y - 1, z)] + w[index(x, y, z + 1)] - w[index(x, y, z - 1)])
                - source[index(x, y, z)]
        });
        let mut next = vec![0.0; n * n * n];
        for _ in 0..PRESSURE_STEPS {
            let p = &self.pressure;
            each(n, &mut next, |x, y, z| {
                // Außen offen, unten auf Wunsch fester Boden
                if x == 0 || z == 0 || x == n - 1 || y == n - 1 || z == n - 1 || (y == 0 && !ground) {
                    return 0.0;
                }
                let below = if y == 0 { p[index(x, y, z)] } else { p[index(x, y - 1, z)] };
                (p[index(x - 1, y, z)] + p[index(x + 1, y, z)] + below + p[index(x, y + 1, z)]
                    + p[index(x, y, z - 1)] + p[index(x, y, z + 1)] - divergence[index(x, y, z)]) / 6.0
            });
            std::mem::swap(&mut self.pressure, &mut next);
        }
        let p = &self.pressure;
        for (axis, field) in [&mut self.u, &mut self.v, &mut self.w].into_iter().enumerate() {
            let old = std::mem::take(field);
            let mut new = vec![0.0; old.len()];
            each(n, &mut new, |x, y, z| {
                if x == 0 || z == 0 || x == n - 1 || y == n - 1 || z == n - 1 {
                    return 0.0;
                }
                if y == 0 {
                    return if ground && axis == 1 { 0.0 } else { old[index(x, y, z)] };
                }
                let slope = match axis {
                    0 => p[index(x + 1, y, z)] - p[index(x - 1, y, z)],
                    1 => p[index(x, y + 1, z)] - p[index(x, y - 1, z)],
                    _ => p[index(x, y, z + 1)] - p[index(x, y, z - 1)],
                };
                old[index(x, y, z)] - 0.5 * slope
            });
            *field = new;
        }
    }

    /// Verstärkt vorhandene Wirbel, die das Gitter sonst verschluckt.
    fn swirl(&mut self, strength: f32) {
        let n = self.n;
        let index = |x: usize, y: usize, z: usize| (z * n + y) * n + x;
        let inside = |x: usize, y: usize, z: usize| x > 1 && y > 1 && z > 1 && x < n - 2 && y < n - 2 && z < n - 2;
        let (u, v, w) = (&self.u, &self.v, &self.w);
        let curl = |x: usize, y: usize, z: usize| {
            [
                0.5 * (w[index(x, y + 1, z)] - w[index(x, y - 1, z)] - v[index(x, y, z + 1)] + v[index(x, y, z - 1)]),
                0.5 * (u[index(x, y, z + 1)] - u[index(x, y, z - 1)] - w[index(x + 1, y, z)] + w[index(x - 1, y, z)]),
                0.5 * (v[index(x + 1, y, z)] - v[index(x - 1, y, z)] - u[index(x, y + 1, z)] + u[index(x, y - 1, z)]),
            ]
        };
        let mut size = vec![0.0; n * n * n];
        each(n, &mut size, |x, y, z| {
            if x == 0 || y == 0 || z == 0 || x == n - 1 || y == n - 1 || z == n - 1 {
                return 0.0;
            }
            curl(x, y, z).iter().map(|c| c * c).sum::<f32>().sqrt()
        });
        let force = |axis: usize| {
            let mut result = vec![0.0; n * n * n];
            each(n, &mut result, |x, y, z| {
                if !inside(x, y, z) {
                    return 0.0;
                }
                let g = [
                    size[index(x + 1, y, z)] - size[index(x - 1, y, z)],
                    size[index(x, y + 1, z)] - size[index(x, y - 1, z)],
                    size[index(x, y, z + 1)] - size[index(x, y, z - 1)],
                ];
                let length = (g[0] * g[0] + g[1] * g[1] + g[2] * g[2]).sqrt() + 1e-5;
                let c = curl(x, y, z);
                let (a, b) = ((axis + 1) % 3, (axis + 2) % 3);
                strength * (g[a] * c[b] - g[b] * c[a]) / length
            });
            result
        };
        let forces = [force(0), force(1), force(2)];
        for (field, add) in [&mut self.u, &mut self.v, &mut self.w].into_iter().zip(&forces) {
            for (value, more) in field.iter_mut().zip(add) {
                *value += more;
            }
        }
    }

    fn step(&mut self, scene: Scene, s: &Settings, tick: usize) {
        let n = self.n;
        let unit = n as f32 / 192.0;
        let mut source = vec![0.0; n * n * n];
        self.feed(scene, tick);

        // Verbrennung: Treibstoff wird zu Hitze, Rauch und Ausdehnung.
        for i in 0..self.fuel.len() {
            let burn = (self.fuel[i] * 0.16).min(self.fuel[i]);
            if burn > 0.0 {
                self.fuel[i] -= burn;
                self.heat[i] = (self.heat[i] + burn * 5.0).min(3.2);
                self.smoke[i] += burn * 1.5;
                source[i] = burn * 0.5;
            }
            self.heat[i] = (self.heat[i] - s.cooling * (0.25 + self.heat[i] * self.heat[i] * 0.4)).max(0.0);
            self.smoke[i] *= 1.0 - s.smoke_fade;
        }
        for i in 0..self.v.len() {
            self.v[i] += (self.heat[i] * s.buoyancy - self.smoke[i].min(3.0) * s.weight) * unit;
            self.u[i] *= 1.0 - s.drag;
            self.v[i] *= 1.0 - s.drag;
            self.w[i] *= 1.0 - s.drag;
        }
        self.swirl(s.swirl);
        self.project(&source, scene != Scene::Puff);
        let u = self.advect(&self.u, false);
        let v = self.advect(&self.v, false);
        let w = self.advect(&self.w, false);
        self.smoke = self.advect(&self.smoke, true);
        self.heat = self.advect(&self.heat, true);
        self.fuel = self.advect(&self.fuel, true);
        (self.u, self.v, self.w) = (u, v, w);
    }

    /// Was die Szene nachlegt.
    fn feed(&mut self, scene: Scene, tick: usize) {
        let n = self.n;
        let size = n as f32;
        for z in 0..n {
            for y in 0..n {
                for x in 0..n {
                    let i = (z * n + y) * n + x;
                    let (px, py, pz) = (x as f32 / size - 0.5, y as f32 / size, z as f32 / size - 0.5);
                    let rough = |scale: f32, seed| layered(px * scale + 9.0, py * scale + 9.0, pz * scale + 9.0, seed);
                    match scene {
                        Scene::Fireball if tick == 0 => {
                            let r = (px * px + (py - 0.1) * (py - 0.1) * 1.3 + pz * pz).sqrt();
                            let edge = 0.135 + rough(14.0, 1) * 0.12;
                            if r < edge {
                                self.fuel[i] = 2.4 + rough(26.0, 5) * 2.0;
                                self.heat[i] = 2.4;
                                let push = size * 0.034 * (1.0 + rough(12.0, 2) * 3.0);
                                self.u[i] = px / r.max(0.02) * push;
                                self.v[i] = (py - 0.05) / r.max(0.02) * push * 1.2;
                                self.w[i] = pz / r.max(0.02) * push;
                            }
                        }
                        Scene::Puff if tick == 0 => {
                            let r = (px * px + (py - 0.5) * (py - 0.5) + pz * pz).sqrt();
                            let body = 0.17 + rough(9.0, 11) * 0.2;
                            self.smoke[i] = ((body - r) * 40.0).clamp(0.0, 1.0) * (0.8 + rough(20.0, 3));
                            let push = size * 0.011;
                            self.u[i] = px / r.max(0.03) * push * (r * 6.0).min(1.0) + rough(7.0, 21) * push * 3.0;
                            self.v[i] = (py - 0.5) / r.max(0.03) * push * (r * 6.0).min(1.0) + rough(7.0, 22) * push * 3.0;
                            self.w[i] = pz / r.max(0.03) * push * (r * 6.0).min(1.0) + rough(7.0, 23) * push * 3.0;
                        }
                        Scene::Dirt if tick < 4 => {
                            // Erde spritzt in einzelnen Strahlen hoch.
                            let r = (px * px + pz * pz).sqrt();
                            if py < 0.05 && r < 0.12 {
                                let jets = noise(px * 34.0 + 50.0, 3.0, pz * 34.0 + 50.0, 4);
                                self.smoke[i] = 3.0 * jets;
                                self.v[i] = size * 0.11 * (0.2 + jets * jets * 2.0) * (1.0 - r * 5.0);
                                self.u[i] = px * size * 0.42 * (0.4 + jets);
                                self.w[i] = pz * size * 0.42 * (0.4 + jets);
                            }
                        }
                        Scene::Flame => {
                            let r = (px * px + pz * pz).sqrt();
                            let t = tick as f32 * 0.05;
                            let flicker = noise(px * 18.0 + 40.0, t * 3.0, pz * 18.0 + 40.0, 8);
                            if py < 0.035 && r < 0.11 * (0.55 + flicker) {
                                self.fuel[i] = 0.5 * flicker;
                                self.v[i] += size * 0.0012;
                                self.u[i] += (noise(t * 2.0, py * 9.0, 1.0, 31) - 0.5) * size * 0.0025;
                            }
                        }
                        _ => {}
                    }
                }
            }
        }
    }

    /// Seitenansicht: Licht von oben links, Blick entlang z.
    fn render(&self, thickness: f32, out: &mut Vec<u8>) {
        let n = self.n;
        let index = |x: usize, y: usize, z: usize| (z * n + y) * n + x;
        let absorb = thickness * 192.0 / n as f32;
        // Wie viel Sonne kommt an jeder Stelle an? Von oben nach unten, je Schicht etwas versetzt.
        let mut light = vec![1.0f32; n * n * n];
        for y in (0..n - 1).rev() {
            for z in 0..n {
                for x in 0..n {
                    let from = index(x.saturating_sub(usize::from(y % 2 == 0)), y + 1, (z + usize::from(y % 3 == 0)).min(n - 1));
                    light[index(x, y, z)] = light[from] * (-self.smoke[from] * absorb * 0.55).exp();
                }
            }
        }
        let mut picture = vec![[0.0f32; 4]; n * n];
        std::thread::scope(|scope| {
            for (row, line) in picture.chunks_mut(n).enumerate() {
                let light = &light;
                scope.spawn(move || {
                    let y = n - 1 - row;
                    for (x, pixel) in line.iter_mut().enumerate() {
                        let (mut lit, mut glow, mut back, mut clear) = (0.0, 0.0, 0.0, 1.0f32);
                        for z in 0..n {
                            let i = index(x, y, z);
                            let part = 1.0 - (-self.smoke[i] * absorb).exp();
                            let heat = self.heat[i];
                            lit += clear * part * light[i];
                            back += clear * part * (0.35 + 0.65 * (z as f32 / n as f32));
                            glow += clear * heat * heat * 0.03 * 192.0 / n as f32;
                            clear *= 1.0 - part;
                            if clear < 0.004 {
                                break;
                            }
                        }
                        let solid = 1.0 - clear;
                        *pixel = [lit / solid.max(0.01), 1.0 - (-glow).exp(), back / solid.max(0.01), solid];
                    }
                });
            }
        });
        for pixel in picture {
            out.extend(pixel.map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8));
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let [_, scene, grid, target] = &args[..] else {
        eprintln!("Aufruf: fluid fireball|puff|dirt|flame GITTER ZIEL");
        std::process::exit(2);
    };
    let n: usize = grid.parse().expect("Gittergröße");
    let (scene, settings) = match scene.as_str() {
        "fireball" => (Scene::Fireball, Settings {
            steps: 2, warm_up: 1, buoyancy: 0.05, weight: 0.004, swirl: 0.34, smoke_fade: 0.004,
            cooling: 0.022, thickness: 0.075, drag: 0.012,
        }),
        "puff" => (Scene::Puff, Settings {
            steps: 2, warm_up: 6, buoyancy: 0.0, weight: -0.006, swirl: 0.3, smoke_fade: 0.013,
            cooling: 0.05, thickness: 0.05, drag: 0.016,
        }),
        "dirt" => (Scene::Dirt, Settings {
            steps: 2, warm_up: 4, buoyancy: 0.0, weight: 0.035, swirl: 0.2, smoke_fade: 0.008,
            cooling: 0.05, thickness: 0.09, drag: 0.012,
        }),
        _ => (Scene::Flame, Settings {
            steps: 2, warm_up: 110, buoyancy: 0.062, weight: 0.002, swirl: 0.3, smoke_fade: 0.03,
            cooling: 0.035, thickness: 0.035, drag: 0.01,
        }),
    };
    let mut gas = Gas::new(n);
    let mut tick = 0;
    let mut pictures = Vec::new();
    // Flammen laufen in Schleife, dafür braucht es ein paar Bilder mehr zum Überblenden.
    let frames = if scene == Scene::Flame { FRAMES + 12 } else { FRAMES };
    for frame in 0..frames {
        for _ in 0..if frame == 0 { settings.warm_up } else { settings.steps } {
            gas.step(scene, &settings, tick);
            tick += 1;
        }
        gas.render(settings.thickness, &mut pictures);
    }
    std::fs::File::create(target).and_then(|mut f| f.write_all(&pictures)).expect("Schreiben");
}
