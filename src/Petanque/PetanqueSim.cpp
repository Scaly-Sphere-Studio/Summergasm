#include "Petanque/PetanqueSim.hpp"

#include <algorithm>
#include <cmath>

namespace Petanque {

    char const* phaseName(Phase phase)
    {
        switch (phase) {
        case Phase::Hand: return "hand";
        case Phase::Flight: return "flight";
        case Phase::Rolling: return "rolling";
        case Phase::Rest: return "rest";
        case Phase::Dead: return "dead";
        }
        return "?";
    }

    namespace {
        // A rolling sphere accelerates by 5/7 of g along a slope
        constexpr float rolling_slope = 5.f / 7.f;

        bool moving(Phase p) { return p == Phase::Flight || p == Phase::Rolling; }
        bool onCourt(Phase p) { return p == Phase::Flight || p == Phase::Rolling || p == Phase::Rest; }
        glm::vec2 perp(glm::vec2 v) { return { -v.y, v.x }; }
    }

    PetanqueSim::PetanqueSim(TerrainMap::Shared terrain)
        : _terrain(std::move(terrain))
    {
        if (!_terrain)
            _terrain = TerrainMap::create(320, 112, 10.f, 3.5f, 4);
    }

    PetanqueSim::Shared PetanqueSim::create(TerrainMap::Shared terrain)
    {
        return Shared(new PetanqueSim(std::move(terrain)));
    }

    int PetanqueSim::addBall(BallKind kind, int team, int owner)
    {
        Ball b;
        b.id = _next_id++;
        b.kind = kind;
        b.team = team;
        b.owner = owner;
        b.r = kind == BallKind::Cochonnet ? params.cochonnet_radius : params.boule_radius;
        b.m = kind == BallKind::Cochonnet ? params.cochonnet_mass : params.boule_mass;
        _balls.push_back(b);
        return b.id;
    }

    void PetanqueSim::removeBall(int id)
    {
        // (its pending dent, shown already: kept)
        if (Ball* b = getBall(id))
            _flushCrater(*b, true);
        std::erase_if(_balls, [id](Ball const& b) { return b.id == id; });
    }

    void PetanqueSim::clearBalls()
    {
        for (Ball& b : _balls)
            _flushCrater(b, true);
        _balls.clear();
        _events.clear();
        _acc = 0.f;
    }

    Ball* PetanqueSim::getBall(int id)
    {
        auto const it = std::find_if(_balls.begin(), _balls.end(), [id](Ball const& b) { return b.id == id; });
        return it == _balls.end() ? nullptr : &*it;
    }

    Ball const* PetanqueSim::getBall(int id) const
    {
        auto const it = std::find_if(_balls.cbegin(), _balls.cend(), [id](Ball const& b) { return b.id == id; });
        return it == _balls.cend() ? nullptr : &*it;
    }

    void PetanqueSim::setMods(int id, BallMods const& mods)
    {
        if (Ball* b = getBall(id))
            b->mods = mods;
    }

    void PetanqueSim::clearMods(int id)
    {
        setMods(id, BallMods{});
    }

    void PetanqueSim::place(int id, float x, float y, float z)
    {
        Ball* b = getBall(id);
        if (!b)
            return;
        b->p = glm::vec3(x, y, _terrain->height(x, y) + b->r + std::max(z, 0.f));
        b->v = glm::vec3(0.f);
        b->phase = z > 0.f ? Phase::Flight : Phase::Rest;
        b->thrown = false;
        b->landed = z <= 0.f;
        b->steer_t = 0.f;
        b->steer_input = 0.f;
    }

    void PetanqueSim::pickUp(int id)
    {
        if (Ball* b = getBall(id)) {
            b->phase = Phase::Hand;
            b->v = glm::vec3(0.f);
            b->thrown = false;
            b->landed = false;
        }
    }

    namespace {
        void launch(Ball& b, TerrainMap const& terrain, glm::vec3 origin, float angle, float speed, float loft)
        {
            float const a = glm::radians(angle), l = glm::radians(loft);
            float const vh = speed * std::cos(l);
            b.p = origin;
            b.v = glm::vec3(std::cos(a) * vh, std::sin(a) * vh, speed * std::sin(l));
            float const ground = terrain.height(origin.x, origin.y) + b.r;
            if (b.p.z <= ground + 1e-4f && b.v.z <= 0.f) {
                b.p.z = ground;
                b.v.z = 0.f;
                b.phase = Phase::Rolling;
                b.landed = true;
            }
            else {
                b.phase = Phase::Flight;
                b.landed = false;
            }
            b.thrown = true;
            b.steer_t = 0.f;
            b.steer_input = 0.f;
            b.trail_acc = 0.f;
        }
    }

    void PetanqueSim::throwBall(int id, glm::vec3 origin, float angle, float speed, float loft, float spin)
    {
        Ball* b = getBall(id);
        if (!b)
            return;
        launch(*b, *_terrain, origin, angle, speed, loft);
        b->mods.spin += spin;
    }

    void PetanqueSim::steer(int id, float input)
    {
        if (Ball* b = getBall(id))
            b->steer_input = std::clamp(input, -1.f, 1.f);
    }

    float PetanqueSim::steerAuthority(int id) const
    {
        Ball const* b = getBall(id);
        if (!b || !b->thrown || !moving(b->phase))
            return 0.f;
        float const a = std::exp(-b->steer_t / std::max(params.steer_tau, 1e-3f));
        return a < params.steer_cutoff ? 0.f : a;
    }

    GroundSample PetanqueSim::_ground(Ball const& ball) const
    {
        GroundSample s = _terrain->sample(ball.p.x, ball.p.y);
        if (ball.mods.ignore_material) {
            s.props = _terrain->getMaterial(ball.mods.ignore_as);
            s.disturb = 0.f;
        }
        return s;
    }

    Ball const* PetanqueSim::_cochonnet() const
    {
        for (Ball const& b : _balls)
            if (b.kind == BallKind::Cochonnet && onCourt(b.phase))
                return &b;
        return nullptr;
    }

    float PetanqueSim::_random()
    {
        _rng ^= _rng << 13;
        _rng ^= _rng >> 17;
        _rng ^= _rng << 5;
        return static_cast<float>(_rng & 0xffffffU) / 16777216.f;
    }

    float PetanqueSim::_gaussian()
    {
        float const u = std::max(_random(), 1e-7f), v = _random();
        return std::sqrt(-2.f * std::log(u)) * std::cos(6.2831853f * v);
    }

    void PetanqueSim::seed(uint32_t seed)
    {
        _rng = seed ? seed : 0x9e3779b9U;
    }

    bool PetanqueSim::_checkBorders(Ball& b, std::vector<Event>* events)
    {
        float const L = _terrain->getSizeX(), W = _terrain->getSizeY() * 0.5f;
        if (b.p.x - b.r > 0.f && b.p.x + b.r < L && b.p.y - b.r > -W && b.p.y + b.r < W)
            return false;
        b.p.x = std::clamp(b.p.x, b.r, L - b.r);
        b.p.y = std::clamp(b.p.y, -W + b.r, W - b.r);
        float const speed = glm::length(b.v);
        b.v = glm::vec3(0.f);
        b.phase = Phase::Dead;
        if (events)
            events->push_back({ "out", b.id, -1, b.p, speed });
        return true;
    }

    void PetanqueSim::_flushCrater(Ball& b, bool force)
    {
        if (b.crater_r <= 0.f)
            return;
        float const d = glm::length(glm::vec2(b.p) - glm::vec2(b.crater));
        if (!force && d < b.crater_r)
            return;
        // Shown since the landing: now felt too
        _terrain->stampCrater(b.crater.x, b.crater.y, b.crater_r, -b.crater.z, 0.22f, true);
        _terrain->stampCrater(b.crater.x, b.crater.y, b.crater_r, b.crater.z, 0.22f);
        b.crater_r = 0.f;
        // Stopped in it: sinks into it
        if (b.phase == Phase::Rest)
            b.p.z = _terrain->height(b.p.x, b.p.y) + b.r;
    }

    void PetanqueSim::_integrate(Ball& b, float h, bool noisy, bool write, std::vector<Event>* events)
    {
        if (write)
            _flushCrater(b, !moving(b.phase));
        if (!moving(b.phase))
            return;
        float const g = params.gravity;
        float const mass = b.m * std::max(b.mods.mass, 0.01f);
        float authority = 0.f;
        if (b.thrown) {
            authority = std::exp(-b.steer_t / std::max(params.steer_tau, 1e-3f));
            if (authority < params.steer_cutoff)
                authority = 0.f;
            b.steer_t += h;
        }
        float const steer = b.steer_input * authority * b.mods.steer;

        if (b.phase == Phase::Flight) {
            glm::vec2 const vxy(b.v);
            float const s = glm::length(vxy);
            glm::vec2 const side = s > 1e-4f ? perp(vxy) / s : glm::vec2(0.f);
            glm::vec3 a(0.f, 0.f, -g);
            a -= params.air_drag * b.mods.air_drag * glm::length(b.v) * b.v;
            a += glm::vec3(side * (b.mods.spin + steer * params.steer_accel_air), 0.f);
            b.v += a * h;
            b.p += b.v * h;
            if (_checkBorders(b, events))
                return;

            float const ground = _terrain->height(b.p.x, b.p.y);
            if (b.p.z - b.r > ground || b.v.z >= 0.f)
                return;

            // Landing
            GroundSample const s0 = _ground(b);
            b.p.z = ground + b.r;
            float const vz = -b.v.z;
            float const energy = 0.5f * mass * vz * vz;
            bool const first = !b.landed;
            b.landed = true;
            if (write) {
                // Dent: deeper on softer ground & for steeper landings (a
                // plombée digs more than a demi-portée of the same energy),
                // easing into a cap (half the radius) instead of clipping
                float const steep_in = vz / std::max(glm::length(b.v), 1e-4f);
                float const raw = s0.props.softness * energy * steep_in * params.crater_scale * b.mods.crater;
                float const cap = b.r * 0.5f;
                float const depth = cap * (1.f - std::exp(-raw / cap));
                if (depth > 1e-4f) {
                    _flushCrater(b, true);
                    b.crater = glm::vec3(b.p.x, b.p.y, depth);
                    b.crater_r = b.r * 1.4f;
                    // Seen at once (felt once the ball is out of it, see _flushCrater)
                    _terrain->stampCrater(b.crater.x, b.crater.y, b.crater_r, depth, 0.22f, true);
                }
                if (first && b.mods.paint_material >= 0 && b.mods.paint_radius > 0.f)
                    _terrain->paintCircle(b.mods.paint_material, b.p.x, b.p.y, b.mods.paint_radius, 1.f, 0.5f);
            }
            if (events)
                events->push_back({ first ? "land" : "bounce", b.id, -1, b.p, vz });
            if (b.mods.stick_on_land && first) {
                b.v = glm::vec3(0.f);
                b.phase = Phase::Rest;
                if (events)
                    events->push_back({ "stop", b.id, -1, b.p, 0.f });
                return;
            }
            // Steep landings (plombée) lose more of their horizontal speed,
            // grazing ones (a roulette's hops) almost none of it
            float const speed_in = std::max(glm::length(b.v), 1e-4f);
            float const steep = vz / speed_in;
            float const keep = std::pow(1.f - std::clamp(s0.props.absorb * b.mods.absorb, 0.f, 1.f),
                steep * (1.5f + 4.f * steep));
            b.v.x *= keep;
            b.v.y *= keep;
            float const up = vz * std::clamp(s0.props.restitution * b.mods.restitution, 0.f, 0.95f);
            if (up < params.bounce_min) {
                b.v.z = 0.f;
                b.phase = Phase::Rolling;
            }
            else
                b.v.z = up;
            return;
        }

        // Rolling
        GroundSample const s0 = _ground(b);
        glm::vec2 vxy(b.v);
        float const kind_friction = b.kind == BallKind::Cochonnet ? params.cochonnet_roll_friction : 1.f;
        float const mu = std::max(s0.props.roll_friction * b.mods.roll_friction * kind_friction
            + s0.disturb * s0.props.disturb_gain, 0.f);
        float const drag = std::max(s0.props.drag * b.mods.drag, 0.f);
        glm::vec2 const slope = -g * rolling_slope * s0.gradient;
        glm::vec2 accel = slope;
        float const speed0 = glm::length(vxy);
        glm::vec2 const side = speed0 > 1e-4f ? perp(vxy) / speed0 : glm::vec2(0.f);
        accel += side * (0.5f * b.mods.spin + steer * params.steer_accel_roll * s0.props.grip);
        vxy += accel * h;
        // Magnet: only bends the path of a rolling ball toward the cochonnet,
        // by an angle proportional to the distance rolled. It never adds speed,
        // so a plombée that barely rolls is barely affected.
        if (b.mods.magnet > 0.f && speed0 > 1e-4f) {
            if (Ball const* c = _cochonnet(); c && c->id != b.id) {
                glm::vec2 const d = glm::vec2(c->p) - glm::vec2(b.p);
                float const dist = glm::length(d);
                float const gap = dist - b.r - c->r;
                if (gap > 0.01f && dist < b.mods.magnet_radius) {
                    float const pull = 1.f - dist / b.mods.magnet_radius;
                    float const delta = std::atan2(vxy.x * d.y - vxy.y * d.x, glm::dot(vxy, d));
                    float const max_turn = b.mods.magnet * pull * speed0 * h;
                    float const ang = std::clamp(delta, -max_turn, max_turn);
                    float const c_ = std::cos(ang), s_ = std::sin(ang);
                    vxy = glm::vec2(vxy.x * c_ - vxy.y * s_, vxy.x * s_ + vxy.y * c_);
                }
            }
        }
        // Friction & drag slow it down, never backward
        float const speed = glm::length(vxy);
        float const friction = mu * g + drag * speed;
        float new_speed = std::max(speed - friction * h, 0.f);
        if (speed > 1e-6f)
            vxy *= new_speed / speed;
        // Random kicks (gravel)
        float const defl = s0.props.deflection * b.mods.deflection;
        if (noisy && defl > 0.f && new_speed > 1e-4f) {
            float const ang = _gaussian() * defl * std::sqrt(new_speed * h);
            float const c = std::cos(ang), sn = std::sin(ang);
            vxy = glm::vec2(vxy.x * c - vxy.y * sn, vxy.x * sn + vxy.y * c);
        }
        b.p.x += vxy.x * h;
        b.p.y += vxy.y * h;
        // (seen sitting in the fresh dents; the slopes felt are height()'s)
        b.p.z = _terrain->displayHeight(b.p.x, b.p.y) + b.r;
        b.v = glm::vec3(vxy, 0.f);
        if (write && params.trail_disturb > 0.f) {
            b.trail_acc += new_speed * h;
            if (b.trail_acc > 0.03f && new_speed > 1e-4f) {
                // Behind the ball: it doesn't roll on its own trail
                glm::vec2 const back = glm::vec2(b.p) - vxy / new_speed * (b.r * 1.3f);
                _terrain->disturb(back.x, back.y, b.r * 0.9f, params.trail_disturb * b.trail_acc
                    * std::clamp(s0.props.softness / 0.003f, 0.2f, 3.f));
                b.trail_acc = 0.f;
            }
        }
        if (_checkBorders(b, events))
            return;
        // Stops when slow, if the slope can't keep it going
        if (new_speed < params.stop_speed && glm::length(slope) < mu * g * 1.2f + 1e-4f) {
            b.v = glm::vec3(0.f);
            b.phase = Phase::Rest;
            // Sinks in soft ground
            if (write && drag > 0.5f)
                _terrain->stampCrater(b.p.x, b.p.y, b.r * 1.1f, 0.002f * drag, 0.25f);
            if (events)
                events->push_back({ "stop", b.id, -1, b.p, 0.f });
        }
    }

    void PetanqueSim::_collide(std::vector<Event>* events)
    {
        for (size_t i = 0; i < _balls.size(); ++i) {
            Ball& a = _balls[i];
            if (!onCourt(a.phase))
                continue;
            for (size_t j = i + 1; j < _balls.size(); ++j) {
                Ball& b = _balls[j];
                if (!onCourt(b.phase) || (!moving(a.phase) && !moving(b.phase)))
                    continue;
                glm::vec3 delta = b.p - a.p;
                // Both on the ground: pushed apart horizontally
                bool const grounded = a.phase != Phase::Flight && b.phase != Phase::Flight;
                if (grounded)
                    delta.z = 0.f;
                float const dist = glm::length(delta);
                float const min_dist = a.r + b.r;
                if (dist >= min_dist || dist < 1e-6f)
                    continue;
                glm::vec3 const n = delta / dist;
                bool const coch_pair = a.kind == BallKind::Cochonnet || b.kind == BallKind::Cochonnet;
                // A ball coming down on the cochonnet lying on the ground:
                // the ground takes (most of) the vertical part of the push
                glm::vec3 nr = n;
                Ball const* low = a.kind == BallKind::Cochonnet ? &a : b.kind == BallKind::Cochonnet ? &b : nullptr;
                if (low && !grounded && low->phase != Phase::Flight) {
                    glm::vec3 const m(n.x, n.y, n.z * std::clamp(params.cochonnet_pinch, 0.f, 1.f));
                    if (glm::length(m) > 1e-4f)
                        nr = glm::normalize(m);
                }
                float const ma = a.m * std::max(a.mods.mass, 0.01f), mb = b.m * std::max(b.mods.mass, 0.01f);
                float const overlap = min_dist - dist;
                a.p -= n * overlap * mb / (ma + mb);
                b.p += n * overlap * ma / (ma + mb);
                float const vrel = glm::dot(b.v - a.v, nr);
                if (vrel >= 0.f)
                    continue;
                float const e = coch_pair ? params.cochonnet_restitution : params.ball_restitution;
                float const impulse = -(1.f + e) * vrel / (1.f / ma + 1.f / mb);
                a.v -= nr * impulse / ma;
                b.v += nr * impulse / mb;
                if (low && params.cochonnet_max_speed > 0.f) {
                    Ball& c = low == &a ? a : b;
                    glm::vec2 const vh(c.v);
                    float const sp = glm::length(vh);
                    if (sp > params.cochonnet_max_speed) {
                        glm::vec2 const capped = vh * (params.cochonnet_max_speed / sp);
                        c.v.x = capped.x;
                        c.v.y = capped.y;
                    }
                }
                for (Ball* ball : { &a, &b }) {
                    if (ball->phase == Phase::Rest)
                        ball->phase = Phase::Rolling;
                    if (ball->phase == Phase::Rolling)
                        ball->v.z = 0.f;
                }
                if (events)
                    events->push_back({ "hit", a.id, b.id, (a.p + b.p) * 0.5f, -vrel });
                _checkBorders(a, events);
                _checkBorders(b, events);
            }
        }
    }

    void PetanqueSim::step(float dt)
    {
        dt = std::clamp(dt, 0.f, 0.1f);
        float const h = 1.f / std::max(params.substep_hz, 30.f);
        _acc += dt;
        int n = 0;
        while (_acc >= h && n < params.max_substeps) {
            for (Ball& b : _balls)
                _integrate(b, h, true, true, &_events);
            _collide(&_events);
            _acc -= h;
            ++n;
        }
        if (n >= params.max_substeps)
            _acc = 0.f;
        for (Ball& b : _balls)
            b.steer_input = 0.f;
    }

    std::vector<Event> PetanqueSim::pollEvents()
    {
        std::vector<Event> events;
        events.swap(_events);
        return events;
    }

    bool PetanqueSim::isSettled() const
    {
        return std::none_of(_balls.cbegin(), _balls.cend(), [](Ball const& b) { return moving(b.phase); });
    }

    float PetanqueSim::distance(int a, int b) const
    {
        Ball const* ba = getBall(a);
        Ball const* bb = getBall(b);
        if (!ba || !bb)
            return INFINITY;
        return std::max(glm::length(glm::vec2(ba->p) - glm::vec2(bb->p)) - ba->r - bb->r, 0.f);
    }

    Prediction PetanqueSim::predict(glm::vec3 origin, float angle, float speed, float loft, float spin,
        BallMods const& mods, BallKind kind, bool full, float point_dt) const
    {
        Prediction pred;
        Ball b;
        b.kind = kind;
        b.r = kind == BallKind::Cochonnet ? params.cochonnet_radius : params.boule_radius;
        b.m = kind == BallKind::Cochonnet ? params.cochonnet_mass : params.boule_mass;
        b.mods = mods;
        b.mods.spin += spin;
        launch(b, *_terrain, origin, angle, speed, loft);
        b.thrown = false;   // no steering
        float const h = 1.f / std::max(params.substep_hz, 30.f);
        // (const: integrate on a copy of the RNG-free path)
        PetanqueSim& self = const_cast<PetanqueSim&>(*this);
        pred.points.push_back(b.p);
        float t = 0.f, next_point = point_dt;
        bool was_landed = b.landed;
        if (b.landed) {
            pred.landed = true;
            pred.land = glm::vec2(b.p);
        }
        while (t < 20.f && moving(b.phase)) {
            self._integrate(b, h, false, false, nullptr);
            t += h;
            if (b.landed && !was_landed) {
                was_landed = true;
                pred.landed = true;
                pred.land = glm::vec2(b.p);
                pred.points.push_back(b.p);
                if (!full)
                    break;
            }
            if (t >= next_point) {
                pred.points.push_back(b.p);
                next_point += point_dt;
            }
        }
        if (pred.points.back() != b.p)
            pred.points.push_back(b.p);
        pred.out = b.phase == Phase::Dead;
        pred.stop = glm::vec2(b.p);
        return pred;
    }

    Prediction PetanqueSim::ghostThrow(int id, glm::vec3 origin, float angle, float speed, float loft, float spin,
        BallMods const& mods, bool full, float point_dt)
    {
        auto const it = std::find_if(_balls.begin(), _balls.end(), [id](Ball const& b) { return b.id == id; });
        if (it == _balls.end())
            return predict(origin, angle, speed, loft, spin, mods, BallKind::Boule, full, point_dt);
        size_t const k = static_cast<size_t>(it - _balls.begin());

        // Saved: put back once done
        std::vector<Ball> const saved_balls = _balls;
        uint32_t const saved_rng = _rng;
        TerrainMap::Snapshot const saved_ground = _terrain->snapshot();

        // The throw, as throwBall then setMods
        launch(_balls[k], *_terrain, origin, angle, speed, loft);
        _balls[k].mods = mods;
        _balls[k].mods.spin += spin;

        // Touching another ball (as _collide sees it)
        auto const touching = [&]() {
            Ball const& b = _balls[k];
            for (size_t j = 0; j < _balls.size(); ++j) {
                Ball const& o = _balls[j];
                if (j == k || !onCourt(o.phase))
                    continue;
                glm::vec3 delta = o.p - b.p;
                if (b.phase != Phase::Flight && o.phase != Phase::Flight)
                    delta.z = 0.f;
                if (glm::length(delta) < b.r + o.r)
                    return true;
            }
            return false;
        };

        Prediction pred;
        float const h = 1.f / std::max(params.substep_hz, 30.f);
        pred.points.push_back(_balls[k].p);
        bool was_landed = _balls[k].landed;
        if (was_landed) {
            pred.landed = true;
            pred.land = glm::vec2(_balls[k].p);
        }
        float t = 0.f, next_point = point_dt;
        while (t < 20.f && moving(_balls[k].phase)) {
            // One substep of step()
            for (Ball& b : _balls)
                _integrate(b, h, true, true, nullptr);
            t += h;
            Ball const& b = _balls[k];
            if (b.landed && !was_landed) {
                was_landed = true;
                pred.landed = true;
                pred.land = glm::vec2(b.p);
                pred.points.push_back(b.p);
                if (!full)
                    break;
            }
            if (touching()) {
                pred.contact = true;
                break;
            }
            _collide(nullptr);
            if (t >= next_point) {
                pred.points.push_back(b.p);
                next_point += point_dt;
            }
        }
        Ball const& b = _balls[k];
        if (pred.points.back() != b.p)
            pred.points.push_back(b.p);
        pred.out = b.phase == Phase::Dead;
        pred.stop = glm::vec2(b.p);

        _balls = saved_balls;
        _rng = saved_rng;
        _terrain->restore(saved_ground);
        return pred;
    }

    float PetanqueSim::solveSpeed(glm::vec3 origin, float angle, float loft, float target_dist,
        BallMods const& mods, BallKind kind, bool full) const
    {
        float lo = 0.1f, hi = 20.f;
        for (int i = 0; i < 28; ++i) {
            float const mid = 0.5f * (lo + hi);
            Prediction const p = predict(origin, angle, mid, loft, 0.f, mods, kind, full, 1.f);
            glm::vec2 const end = full ? p.stop : (p.landed ? p.land : p.stop);
            float const d = glm::length(end - glm::vec2(origin));
            // Dying on a border: too far (or as far as it gets)
            if (p.out || d > target_dist)
                hi = mid;
            else
                lo = mid;
        }
        return 0.5f * (lo + hi);
    }

    void PetanqueSim::renderSide(SSS::GL::Texture::Shared const& texture, int w, int h, glm::vec2 origin,
        float angle, std::vector<glm::vec3> const& points, std::vector<glm::vec3> const& trail,
        float range_m, float height_m) const
    {
        if (!texture || w <= 0 || h <= 0)
            return;
        w = std::min(w, 2048);
        h = std::min(h, 1024);
        std::vector<SSS::RGBA32> px(static_cast<size_t>(w) * h);
        float const back = 0.3f;
        float const sx = w / (range_m + back);
        float const sz = h / (height_m * 1.18f);
        float const ground_row = h - 0.15f * height_m * sz;
        glm::vec2 const dir(std::cos(glm::radians(angle)), std::sin(glm::radians(angle)));
        auto const col_of = [&](float s) { return (s + back) * sx; };
        auto const row_of = [&](float z) { return ground_row - z * sz; };
        auto const put = [&](int x, int y, glm::vec3 c, float a) {
            if (x < 0 || y < 0 || x >= w || y >= h || a <= 0.f)
                return;
            SSS::RGBA32& p = px[static_cast<size_t>(y) * w + x];
            a = std::min(a, 1.f);
            p.r = static_cast<uint8_t>(p.r + (std::clamp(c.r, 0.f, 1.f) * 255.f - p.r) * a);
            p.g = static_cast<uint8_t>(p.g + (std::clamp(c.g, 0.f, 1.f) * 255.f - p.g) * a);
            p.b = static_cast<uint8_t>(p.b + (std::clamp(c.b, 0.f, 1.f) * 255.f - p.b) * a);
        };
        auto const disc = [&](float cx, float cy, float rad, glm::vec3 c, float a) {
            int const r0 = static_cast<int>(std::ceil(rad + 1.f));
            for (int y = static_cast<int>(cy) - r0; y <= static_cast<int>(cy) + r0; ++y)
                for (int x = static_cast<int>(cx) - r0; x <= static_cast<int>(cx) + r0; ++x) {
                    float const d = std::hypot(x + 0.5f - cx, y + 0.5f - cy);
                    put(x, y, c, a * std::clamp(rad + 0.5f - d, 0.f, 1.f));
                }
        };
        // Sky
        for (int y = 0; y < h; ++y) {
            float const t = static_cast<float>(y) / h;
            glm::vec3 const c = glm::mix(glm::vec3(0.55f, 0.72f, 0.9f), glm::vec3(0.93f, 0.92f, 0.86f), t);
            for (int x = 0; x < w; ++x) {
                SSS::RGBA32& p = px[static_cast<size_t>(y) * w + x];
                p.r = static_cast<uint8_t>(c.r * 255.f);
                p.g = static_cast<uint8_t>(c.g * 255.f);
                p.b = static_cast<uint8_t>(c.b * 255.f);
                p.a = 235;
            }
        }
        // Height marks every 0.5 m
        for (float z = 0.5f; z < height_m * 1.1f; z += 0.5f) {
            int const y = static_cast<int>(row_of(z));
            for (int x = 0; x < w; x += 6)
                for (int k = 0; k < 3; ++k)
                    put(x + k, y, glm::vec3(1.f), 0.35f);
        }
        // Ground profile along the line, colored by material (dark outside the court)
        float const L = _terrain->getSizeX(), W = _terrain->getSizeY() * 0.5f;
        float const relief = 6.f;   // heights exaggerated, else invisible
        for (int x = 0; x < w; ++x) {
            float const s = (x + 0.5f) / sx - back;
            glm::vec2 const q = origin + dir * s;
            bool const inside = q.x > 0.f && q.x < L && q.y > -W && q.y < W;
            glm::vec3 top(0.25f, 0.22f, 0.2f);
            float zh = 0.f;
            if (inside) {
                Material const& m = _terrain->getMaterial(_terrain->dominant(q.x, q.y));
                top = 0.5f * (m.color_a + m.color_b);
                zh = _terrain->height(q.x, q.y) * relief;
            }
            int const y0 = static_cast<int>(row_of(zh));
            for (int y = std::max(y0, 0); y < h; ++y) {
                float const depth = (y - y0) / std::max(0.15f * height_m * sz, 1.f);
                put(x, y, top * (y == y0 ? 1.15f : 1.f - 0.45f * std::min(depth, 1.f)), 1.f);
            }
        }
        // Balls near the line, faded with their distance to it
        for (Ball const& b : _balls) {
            if (!onCourt(b.phase))
                continue;
            glm::vec2 const d = glm::vec2(b.p) - origin;
            float const s = glm::dot(d, dir);
            float const lateral = std::abs(d.x * dir.y - d.y * dir.x);
            if (lateral > 0.6f || s < -back)
                continue;
            glm::vec3 const c = b.kind == BallKind::Cochonnet ? glm::vec3(0.85f, 0.3f, 0.15f)
                : (b.team == 0 ? glm::vec3(0.45f, 0.55f, 0.75f) : glm::vec3(0.7f, 0.5f, 0.3f));
            float const rad = std::max(b.r * std::min(sx, sz), 2.f);
            disc(col_of(s), row_of(b.p.z), rad + 1.f, glm::vec3(0.1f), 0.8f * (1.f - lateral / 0.6f));
            disc(col_of(s), row_of(b.p.z), rad, c, 1.f - lateral / 0.6f);
        }
        // Predicted arc: dots
        for (size_t i = 0; i < points.size(); ++i) {
            glm::vec2 const d = glm::vec2(points[i]) - origin;
            float const s = glm::dot(d, dir);
            disc(col_of(s), row_of(points[i].z), 2.6f, glm::vec3(0.1f), 0.6f);
            disc(col_of(s), row_of(points[i].z), 1.8f, glm::vec3(1.f), 1.f);
        }
        // Live trail: a solid line
        for (size_t i = 1; i < trail.size(); ++i) {
            glm::vec2 const a(col_of(glm::dot(glm::vec2(trail[i - 1]) - origin, dir)), row_of(trail[i - 1].z));
            glm::vec2 const b(col_of(glm::dot(glm::vec2(trail[i]) - origin, dir)), row_of(trail[i].z));
            int const steps = std::max(1, static_cast<int>(glm::length(b - a)));
            for (int k = 0; k <= steps; ++k) {
                glm::vec2 const p = glm::mix(a, b, static_cast<float>(k) / steps);
                disc(p.x, p.y, 1.6f, glm::vec3(1.f, 0.55f, 0.15f), 1.f);
            }
        }
        // Frame
        for (int x = 0; x < w; ++x) { put(x, 0, glm::vec3(0.1f), 1.f); put(x, h - 1, glm::vec3(0.1f), 1.f); }
        for (int y = 0; y < h; ++y) { put(0, y, glm::vec3(0.1f), 1.f); put(w - 1, y, glm::vec3(0.1f), 1.f); }
        texture->editRawPixels(px.data(), w, h);
    }
}
