#pragma once

#include "Petanque/TerrainMap.hpp"

// Physics of a pétanque court: boules & cochonnet flying, landing, rolling
// on the TerrainMap's materials, knocking each other, dying on the borders.
// Fixed substeps (deterministic for a given seed). Court meters (see
// TerrainMap), z up, z = 0 the flat ground.
namespace Petanque {

    // Power-up modifiers of a ball (see the game's config): identity by default
    struct BallMods {
        float mass{ 1.f };
        float restitution{ 1.f };
        float absorb{ 1.f };
        float roll_friction{ 1.f };
        float drag{ 1.f };
        float deflection{ 1.f };
        float crater{ 1.f };
        float air_drag{ 1.f };
        // Steering authority (see PetanqueSim::steer)
        float steer{ 1.f };
        // Lateral acceleration (m/s², positive: to the left of the motion)
        float spin{ 0.f };
        // Rolling only: bends the path toward the cochonnet, up to magnet rad
        // per metre rolled (at its centre, fading to 0 at magnet_radius, in m).
        // Never adds speed.
        float magnet{ 0.f };
        float magnet_radius{ 0.8f };
        // Plays as if the ground were all ignore_as (a MaterialId)
        bool ignore_material{ false };
        int ignore_as{ Dirt };
        // Paints this material (MaterialId, -1: none) around its first landing
        int paint_material{ -1 };
        float paint_radius{ 0.f };
        // Stops dead where it first lands
        bool stick_on_land{ false };
    };

    enum class Phase : int { Hand = 0, Flight, Rolling, Rest, Dead };
    char const* phaseName(Phase phase);

    enum class BallKind : int { Boule = 0, Cochonnet = 1 };

    struct Ball {
        int id{ 0 };
        BallKind kind{ BallKind::Boule };
        int team{ 0 };
        int owner{ 0 };
        glm::vec3 p{ 0.f };
        glm::vec3 v{ 0.f };
        float r{ 0.04f };
        float m{ 0.7f };
        Phase phase{ Phase::Hand };
        BallMods mods;
        // Time since thrown, & the steering input of the coming step
        float steer_t{ 0.f };
        float steer_input{ 0.f };
        bool thrown{ false };
        bool landed{ false };
        // Distance rolled since the last trail mark
        float trail_acc{ 0.f };
        // Dent of its last landing (x, y, depth), stamped once the ball has
        // rolled out of it (or stopped in it): a ball isn't trapped in its
        // own crater, as the prediction (which digs nothing) has it.
        // crater_r 0: none pending
        glm::vec3 crater{ 0.f };
        float crater_r{ 0.f };
    };

    struct Event {
        // "land", "bounce", "stop", "hit", "out"
        std::string type;
        int id{ -1 };
        int other{ -1 };
        glm::vec3 p{ 0.f };
        float speed{ 0.f };
    };

    struct SimParams {
        float gravity{ 9.81f };
        float substep_hz{ 240.f };
        int max_substeps{ 24 };
        // Boules & cochonnet (stylized sizes: readable on screen)
        float boule_radius{ 0.055f };
        float boule_mass{ 0.7f };
        float cochonnet_radius{ 0.022f };
        float cochonnet_mass{ 0.015f };
        // Ball against ball
        float ball_restitution{ 0.8f };
        // The cochonnet (wood) against a boule: softer than steel on steel
        float cochonnet_restitution{ 0.8f };
        // Rolling friction of the cochonnet, times the ground's (a light
        // wooden ball loses its speed faster on rough ground)
        float cochonnet_roll_friction{ 1.f };
        // A ball landing on the cochonnet on the ground: share of the hit's
        // vertical part turned into a push (the rest goes into the ground)
        float cochonnet_pinch{ 1.f };
        // Fastest a hit sends the cochonnet (m/s, horizontal; 0: no limit)
        float cochonnet_max_speed{ 0.f };
        // Under this speed (m/s) a rolling ball stops (if the slope lets it)
        float stop_speed{ 0.025f };
        // Under this vertical speed a landing ball stops bouncing
        float bounce_min{ 0.6f };
        // Quadratic air drag: deceleration = air_drag * speed²
        float air_drag{ 0.01f };
        // Landing craters: depth = softness * energy * crater_scale (0: none)
        float crater_scale{ 1.f };
        // Disturbance left by rolling, per meter (0: none)
        float trail_disturb{ 2.0f };
        // Steering: authority exp(-t / steer_tau) since thrown, 0 under
        // steer_cutoff; accelerations at full authority & input
        float steer_tau{ 0.6f };
        float steer_cutoff{ 0.05f };
        float steer_accel_air{ 2.f };
        float steer_accel_roll{ 1.2f };
    };

    // A predicted trajectory (see PetanqueSim::predict)
    struct Prediction {
        std::vector<glm::vec3> points;
        glm::vec2 land{ 0.f };
        glm::vec2 stop{ 0.f };
        bool landed{ false };
        bool out{ false };
        // (ghostThrow) touched another ball: the path ends there
        bool contact{ false };
    };

    class PetanqueSim {
    private:
        explicit PetanqueSim(TerrainMap::Shared terrain);

    public:
        using Shared = std::shared_ptr<PetanqueSim>;
        static Shared create(TerrainMap::Shared terrain);

        SimParams params;
        inline TerrainMap::Shared getTerrain() const noexcept { return _terrain; };

        // Balls: created in the hand (not on the court)
        int addBall(BallKind kind, int team, int owner);
        void removeBall(int id);
        void clearBalls();
        Ball* getBall(int id);
        Ball const* getBall(int id) const;
        inline std::vector<Ball> const& getBalls() const noexcept { return _balls; };
        void setMods(int id, BallMods const& mods);
        void clearMods(int id);
        // At rest at (x, y), on the ground (z: height of its bottom above it)
        void place(int id, float x, float y, float z = 0.f);
        // Back to the hand
        void pickUp(int id);
        // Thrown from origin (its center), along angle (degrees, 0: +x, 90: +y),
        // speed (m/s), loft (degrees above the horizontal), spin (m/s², see BallMods)
        void throwBall(int id, glm::vec3 origin, float angle, float speed, float loft, float spin);

        // Steering of a thrown ball (-1: right, 1: left of its motion) for
        // the next step, then back to 0
        void steer(int id, float input);
        // 0-1, 0 once the steering ran out
        float steerAuthority(int id) const;

        void step(float dt);
        // The events since the last call
        std::vector<Event> pollEvents();
        // No ball flying or rolling
        bool isSettled() const;
        // Gap between two balls' surfaces on the ground plane (meters)
        float distance(int a, int b) const;

        // Trajectory of a throw, alone on the court, without randomness,
        // steering, or terrain changes. full: until it stops (or dies),
        // else until it first lands. A point every point_dt seconds.
        Prediction predict(glm::vec3 origin, float angle, float speed, float loft, float spin,
            BallMods const& mods, BallKind kind, bool full, float point_dt = 1.f / 30.f) const;
        // Trajectory of ball id thrown now, as step() would run it: among
        // the other balls as they lie, the ground's random kicks drawn from
        // the sim's current RNG state, the terrain marked as it goes (its
        // own dents & trail, paint). Run on copies, all put back after: the
        // sim & the terrain are left as they were. Exact as long as nothing
        // moves nor draws from the RNG before the real throw (and no
        // steering). mods: replace the ball's (as setMods right after the
        // throw). full: until it stops (or dies), else until it first lands.
        // Ends at its first contact with another ball (contact).
        Prediction ghostThrow(int id, glm::vec3 origin, float angle, float speed, float loft, float spin,
            BallMods const& mods, bool full, float point_dt = 1.f / 30.f);
        // Speed for a throw to stop (full) / land at target_dist meters
        // from origin (horizontal), by bisection on predict
        float solveSpeed(glm::vec3 origin, float angle, float loft, float target_dist,
            BallMods const& mods, BallKind kind, bool full) const;

        // Side view along a throw's line, drawn into texture (w x h): the
        // ground's profile colored by material, the predicted arc (points,
        // court meters), the balls near the line. range_m: meters shown from
        // the origin, height_m: meters above the ground
        void renderSide(SSS::GL::Texture::Shared const& texture, int w, int h, glm::vec2 origin,
            float angle, std::vector<glm::vec3> const& points, std::vector<glm::vec3> const& trail,
            float range_m, float height_m) const;

        void seed(uint32_t seed);

    private:
        TerrainMap::Shared _terrain;
        std::vector<Ball> _balls;
        int _next_id{ 1 };
        std::vector<Event> _events;
        float _acc{ 0.f };
        uint32_t _rng{ 0x9e3779b9U };

        // One substep of a ball. noisy: random deflection, write: terrain
        // changes & events (both off for predictions)
        void _integrate(Ball& ball, float h, bool noisy, bool write, std::vector<Event>* events);
        void _collide(std::vector<Event>* events);
        // Dies if it touches a border: true if it did
        bool _checkBorders(Ball& ball, std::vector<Event>* events);
        // Stamps ball's pending dent if it left it (or force)
        void _flushCrater(Ball& ball, bool force);
        GroundSample _ground(Ball const& ball) const;
        Ball const* _cochonnet() const;
        float _random();
        float _gaussian();
    };
}
