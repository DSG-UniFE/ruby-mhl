# Changelog

## 0.4.0 (unreleased)

### Added

- `MHL::Dynamic` module, for solving sequences of related optimization
  problems over bounded integer vectors with GA or QPSO:
  - `IntegerProblem` describes the search space and maps integer vectors
    to/from (Q)PSO positions;
  - `DynamicSolver` with the `:restart`, `:warm_start` and `:explore`
    strategies;
  - `ChangeDetector` detects changes of the objective function by
    re-evaluating previous best solutions;
  - `SolutionMemory` is an explicit memory of the solutions found for past
    environments;
  - `HypermutationController` (GA) and `AlphaSchedule` (QPSO) implement an
    exploration phase after a change, which then turns into exploitation;
  - `ReconfigurationAwareObjective` adds the weighted cost of reconfiguration
    operations with respect to the previous solution to the objective.
- `IntegerVectorGenotypeSpace`: uniform recombination
  (`recombination_type: :uniform`), random resetting mutation
  (`mutation_type: :reset`), and a per-gene mutation rate (`mutation_rate:`)
  that can be changed at run time.
- `GeneticAlgorithmSolver`: elitism (`elitism:`), partial start populations
  (filled up with random individuals), and `mutation_rate`/`mutation_rate=`
  accessors.
- `QuantumPSOSolver`: constant or time-varying (callable) contraction-expansion
  coefficient (`alpha:`), and partial start positions (filled up with random
  positions).
- `RechenbergController` and `HyperMutationPlusRechenbergController` are now loaded by
  `require 'mhl'`.

### Fixed

- `IntegerVectorGenotypeSpace#get_random` never generated the upper bound of
  the constraints (which are inclusive).
- `RealVectorGenotypeSpace#get_random` generated only integer values when the
  constraints were integers, and could exceed the upper bound when the lower
  and upper bounds coincided.
- `RealVectorGenotypeSpace` power mutation used integer division with integer
  constraints, and raised `ZeroDivisionError` when the lower and upper bounds
  coincided.
- The PSO solvers used `Object#try`, which is only available with
  ActiveSupport.

### Changed

- Ruby 3.2 or later is now required, and Ruby 4.0 is supported.
- `logger` is now an explicit dependency, as it is no longer a default gem
  since Ruby 4.0.
- The `erv` dependency was updated to `~> 0.4.0`.
- Continuous integration moved from Travis CI to GitHub Actions.
- The test suite runs with minitest 6, has a bounded running time, and checks
  the quality of the solutions found.

## 0.3.0 and earlier

See the git history.
