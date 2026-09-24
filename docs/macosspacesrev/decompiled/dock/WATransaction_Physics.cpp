//
// WATransaction_Physics.cpp
// Decompiled Spring Timing Functions and Harmonic Oscillator Curves
// Binary: /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock (macOS 27.2 arm64e)
// Subsystem: Window Animation (WATransaction / WASpringTimingFunction)
//

#include <cmath>
#include <cstdint>
#include <vector>
#include <memory>
#include <algorithm>

// MARK: - Timing Function Enumeration

enum class WATimingFunctionType : uint32_t {
    Linear             = 0,
    EaseIn             = 1,
    EaseOut            = 2,
    EaseInOut          = 3,
    Default            = 4,
    Spring             = 5,
    SpringCriticallyDamped = 6,
    SpringBouncy       = 7,
    Decelerate         = 8
};

// MARK: - WASpringTimingFunction Implementation

/// Damped harmonic oscillator implementation in Dock.app:
/// Differential equation: m * x'' + c * x' + k * x = 0
/// Normalized mass m = 1.0
/// Stiffness k = 1000.0 (undamped natural frequency omega_0 = sqrt(k) ~ 31.62 rad/s)
/// Damping coefficient c = 2 * zeta * omega_0
class WASpringTimingFunction {
public:
    double mass;             // Normalized: 1.0
    double stiffness;        // k: default 1000.0 N/m (or pt/s^2)
    double damping;          // c: default 63.245 (zeta = 1.0)
    double initialVelocity;  // v0: points/sec from finger release
    double omega0;           // sqrt(k / m)
    double zeta;             // c / (2 * sqrt(k * m))
    double omega1;           // sqrt(omega0^2 - beta^2) if underdamped
    double beta;             // c / (2 * m) = zeta * omega0

    WASpringTimingFunction(
        double stiffness = 1000.0,
        double dampingRatio = 1.0,
        double initialVelocity = 0.0,
        double mass = 1.0
    ) : mass(mass),
        stiffness(stiffness),
        initialVelocity(initialVelocity) {
        
        this->omega0 = std::sqrt(this->stiffness / this->mass);
        this->zeta = dampingRatio;
        this->beta = this->zeta * this->omega0;
        this->damping = 2.0 * this->mass * this->beta;

        if (this->zeta < 1.0) {
            this->omega1 = std::sqrt(this->omega0 * this->omega0 - this->beta * this->beta);
        } else {
            this->omega1 = 0.0;
        }
    }

    /// Evaluates progress x(t) in [0.0, 1.0] given elapsed time t >= 0
    /// Initial condition: x(0) = 0.0, target = 1.0, initial velocity = v0
    double solve(double t) const {
        if (t <= 0.0) return 0.0;

        // Coordinate shift: y(t) = x(t) - 1.0 -> y(0) = -1.0, target y = 0.0
        double y0 = -1.0;
        double v0 = this->initialVelocity;
        double A = this->beta * y0 + v0;

        if (std::abs(this->zeta - 1.0) < 1e-5) {
            // Critically Damped (zeta == 1.0):
            // y(t) = e^(-beta * t) * (y0 + A * t)
            double expFactor = std::exp(-this->beta * t);
            double y = expFactor * (y0 + A * t);
            return 1.0 + y;
        } else if (this->zeta < 1.0) {
            // Underdamped (zeta < 1.0):
            // y(t) = e^(-beta * t) * (y0 * cos(omega1 * t) + (A / omega1) * sin(omega1 * t))
            double expFactor = std::exp(-this->beta * t);
            double cosPart = y0 * std::cos(this->omega1 * t);
            double sinPart = (A / this->omega1) * std::sin(this->omega1 * t);
            double y = expFactor * (cosPart + sinPart);
            return 1.0 + y;
        } else {
            // Overdamped (zeta > 1.0):
            double omega2 = std::sqrt(this->beta * this->beta - this->omega0 * this->omega0);
            double expFactor = std::exp(-this->beta * t);
            double coshPart = y0 * std::cosh(omega2 * t);
            double sinhPart = (A / omega2) * std::sinh(omega2 * t);
            double y = expFactor * (coshPart + sinhPart);
            return 1.0 + y;
        }
    }

    /// Evaluates instantaneous velocity x'(t)
    double solveVelocity(double t) const {
        if (t <= 0.0) return this->initialVelocity;

        double y0 = -1.0;
        double v0 = this->initialVelocity;
        double A = this->beta * y0 + v0;

        if (std::abs(this->zeta - 1.0) < 1e-5) {
            // y'(t) = e^(-beta * t) * (A - beta * (y0 + A * t))
            double expFactor = std::exp(-this->beta * t);
            return expFactor * (A - this->beta * (y0 + A * t));
        } else if (this->zeta < 1.0) {
            double expFactor = std::exp(-this->beta * t);
            double term1 = (A - this->beta * y0) * std::cos(this->omega1 * t);
            double term2 = (this->omega1 * y0 + (this->beta * A) / this->omega1) * std::sin(this->omega1 * t);
            return expFactor * (term1 - term2);
        } else {
            double omega2 = std::sqrt(this->beta * this->beta - this->omega0 * this->omega0);
            double expFactor = std::exp(-this->beta * t);
            double term1 = (A - this->beta * y0) * std::cosh(omega2 * t);
            double term2 = (omega2 * y0 - (this->beta * A) / omega2) * std::sinh(omega2 * t);
            return expFactor * (term1 + term2);
        }
    }

    /// Computes analytical settlement duration to within tolerance epsilon (default 1e-4).
    /// Note: -ln(epsilon) / beta models the pure exponential envelope bound e^(-beta * t) <= epsilon (~291ms).
    /// With the critical damping polynomial (1 + beta * t), residual error at 291ms is ~1.02e-3 (~1.2pt),
    /// with full 1e-4 convergence occurring around ~375ms.
    double settlementDuration(double epsilon = 0.0001) const {
        // Pure exponential envelope approximation:
        // epsilon = exp(-beta * t) => t_settle = -ln(epsilon) / beta
        if (this->beta > 0.0) {
            return -std::log(epsilon) / this->beta;
        }
        return 0.35; // Fallback 350ms
    }
};

// MARK: - Asymptotic Rubber-Banding Overscroll

namespace WAElasticOverscroll {
    constexpr double kDefaultResistance = 0.55; // Standard Apple coefficient c
    constexpr double kDefaultMaxStretch = 0.30; // Max overscroll bound d

    /// Forward rubber-band curve: f(x) = (x * d * c) / (d + c * x)
    inline double computeOverscroll(double delta, double maxBound = kDefaultMaxStretch, double coefficient = kDefaultResistance) {
        if (delta <= 0.0) return 0.0;
        return (delta * maxBound * coefficient) / (maxBound + coefficient * delta);
    }

    /// Inverse rubber-band curve: f^-1(y) = (y * d) / (c * (d - y))
    inline double inverseOverscroll(double y, double maxBound = kDefaultMaxStretch, double coefficient = kDefaultResistance) {
        if (y <= 0.0 || y >= maxBound) return 0.0;
        return (y * maxBound) / (coefficient * (maxBound - y));
    }
}

// MARK: - WATransaction Static Timing Functions

class WATransaction {
public:
    static std::shared_ptr<WASpringTimingFunction> timingFunctionForType(WATimingFunctionType type) {
        switch (type) {
            case WATimingFunctionType::SpringCriticallyDamped:
                // k = 1000.0, zeta = 1.0 (no overshoot, smooth settling ~290ms)
                return std::make_shared<WASpringTimingFunction>(1000.0, 1.0, 0.0, 1.0);

            case WATimingFunctionType::SpringBouncy:
                // k = 900.0, zeta = 0.82 (light natural bounce)
                return std::make_shared<WASpringTimingFunction>(900.0, 0.82, 0.0, 1.0);

            case WATimingFunctionType::Spring:
            case WATimingFunctionType::Default:
            default:
                // System default space switch spring
                return std::make_shared<WASpringTimingFunction>(1000.0, 1.0, 0.0, 1.0);
        }
    }

    /// Projects release velocity onto progress axis to determine commit threshold
    /// Returns: projected displacement x_proj
    static double projectVelocity(double currentProgress, double velocityPointsPerSec, double distancePoints) {
        constexpr double kDecayRate = -3.0045; // 1000 * ln(0.997)
        double normalizedVelocity = velocityPointsPerSec / distancePoints;
        return currentProgress - (normalizedVelocity / kDecayRate);
    }
};
