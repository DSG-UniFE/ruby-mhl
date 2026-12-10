# Changelog

## 0.5.1 (2026-12-10)

### Added

- `GeneticAlgorithmSolver#mutation_strength` (and `mutation_strength=` and
  `mutation_strength_range`), a measure of the size of the mutations that
  grows with it for every genotype: the mean delta (1 /
  `mutation_probability`) for integer genotypes with `:delta` mutation, the
  mean step of power mutation for real genotypes, and the flip probability
  (`mutation_threshold`) for bitstring genotypes.
- `mutation_strength:` option of real genotype spaces, which sets the
  exponent of power mutation (previously fixed at 10, i.e., a strength of
  1/11, still the default).
- `factor:` option of `RechenbergController` (default 1.1, as before), the
  factor by which it changes the mutation strength.
- `HyperMutationPlusRechenbergController#reset_mutation_strength`, and its
  `generations:`, `threshold:` and `factor:` options, passed to its
  `RechenbergController`.
- Documentation of `RechenbergController` (in its source and in the README):
  the origin of the 1/5 success rule [RECHENBERG73, SCHWEFEL81, EIBEN15], why
  it increases the mutation strength after successes, and how it measures
  success in a GA (by the generations that improve the best fitness, a coarser
  measure than the success of each mutation in evolution strategies).

### Fixed

- `RechenbergController` adapted the mutation in the opposite direction to
  Rechenberg's 1/5 success rule: when more than 1/5 of the generations
  improved the best fitness, it increased `mutation_probability`, which makes
  integer mutations **smaller** (their mean is 1 / `mutation_probability`).
  It now adapts the new mutation strength (see above) in the right
  direction: larger mutations when the success rate is above the threshold,
  smaller ones when it is below, and no change when it equals the threshold
  (previously, a decrease). **This changes the behavior of existing runs
  that use it**, also through `HyperMutationPlusRechenbergController`.
- `RechenbergController` and `HyperMutationPlusRechenbergController` failed
  with a `NoMethodError` with real and bitstring GAs: they now work with them
  too. `GeneticAlgorithmSolver#mutation_probability=` now rejects
  non-integer genotypes (it silently replaced their mutation random variable
  with a geometric one).
- `fitness_history` and `front_size_history` were `nil` before the first run:
  they are now empty arrays.

### Changed

- `GreyWolfSolver` accepts an odd number of wolves (at least 4), has 30
  wolves by default, and accepts `max_iterations:` like the other solvers: it
  limits the number of iterations also when an exit condition is given, and,
  without `iterations:`, sets the pace of the search.
- The test suite runs the examples of the README, which now use `fitness:`
  (instead of `height:`) in the PSO and QPSO exit conditions.

## 0.5.0 (2026-12-10)

### Added

- Evaluation of the target function in N child processes
  (`solve(func, processes: N)`) for the GA, PSO, QPSO, multi-swarm QPSO and
  Grey Wolf solvers, as for the multi-objective ones, so that CPU-bound target
  functions run in parallel despite the GVL. `processes:` has priority over
  `concurrent:`.
- `DynamicSolver#optimize` accepts the `concurrent:` and `processes:` options,
  and passes them to the GA or QPSO solver.
- `evaluations` reader in the GA, PSO, QPSO, multi-swarm QPSO and Grey Wolf
  solvers, with the number of evaluations of the target function in the last
  run.
- `max_iterations:` option for the GA, PSO, QPSO, multi-swarm QPSO, NSGA-II,
  MOEA/D and random search solvers. With an exit condition, the search stops
  when either is met.
- `MHL::Evaluation`, which evaluates the target function sequentially, with
  threads or with child processes, and `MHL::ParallelEvaluation.map`.
- `seed:` and `random:` options for the GA, PSO, QPSO, multi-swarm QPSO and
  Grey Wolf solvers, as for the multi-objective ones: every random choice of
  the solver (including those of genotype spaces, particles and swarms) comes
  from one generator, so runs with the same seed are reproducible, also with
  evaluation in threads or child processes. `DynamicSolver` passes its
  `random:` generator to the GA or QPSO solver, so its runs are reproducible
  too.

### Fixed

- The history of the best fitness (`best_positions`) was not reset between
  runs, except in `GreyWolfSolver`.
- `GeneticAlgorithmSolver` failed without a logger unless `quiet: true` was
  given.
- `GreyWolfSolver` could select the same wolf as alpha, beta and delta when
  several wolves had the same fitness. The three leaders are now always
  distinct.
- `GreyWolfSolver` looped forever without an exit condition: it now stops
  after `iterations:`. It also failed without constraints (it created scalar
  positions and clipped them to missing bounds), and its coefficient `a` became
  negative when the exit condition let the search go on past `iterations:`.
- `GreyWolfSolver#best_positions` was not reset between runs.
- The mutation and recombination random variables of the GA always used the
  same fixed seed (the default of the erv gem), so they produced the same
  sequence of values in every run.
- `BitstringGenotypeSpace` one-point crossover never used the last crossover
  point, and failed with bitstrings of 2 bits.

### Changed

- **Breaking:** `GreyWolfSolver` now maximizes the target function, like the
  other single-objective solvers (it minimized it). To keep the previous
  behavior, negate the target function and the returned fitness.
- `GreyWolfSolver` takes the number of dimensions from the constraints when
  `dimensions:` is not given, and requires a population of at least 4 wolves.
  `initialize_poupulation` is now `initialize_population` (the old name is
  kept as an alias).
- Without a seed, all the solvers use a new `Random` generator instead of
  `SecureRandom` and `Kernel#rand`. Since they no longer use Ruby's
  global generator, a target function calling `srand` (e.g., a simulator
  seeding its own runs) no longer affects them (it affected the parts using
  `Kernel#rand`, such as the tournament selection of the GA, NSGA-II and
  MOEA/D, the neighbor selection of MOEA/D, and the Grey Wolf solver).
- All the single-objective solvers return (and pass to the exit condition) a
  hash with `position:` and `fitness:`. The GA result keeps `genotype:`, and
  the PSO, QPSO and multi-swarm QPSO results keep `height:`, with the same
  values.
- `best_positions`, which records the best fitness (or, in the
  multi-objective solvers, the size of the Pareto front) after each iteration,
  is renamed `fitness_history` (`front_size_history` in NSGA-II, MOEA/D and
  random search), is reset by every run, and is now available in
  `ParticleSwarmOptimizationSolver` too. `best_positions` still works, but is
  deprecated: it emits a deprecation warning when they are enabled (e.g., with
  `ruby -W:deprecated`).
- Without an exit condition, the solvers stop after `max_iterations`
  (default 1000) instead of looping forever (`GreyWolfSolver` stops after its
  `iterations:`).
- The `bitstring` gem (from 2010, which also pulled in `versionomy`) is no
  longer a dependency: the genotypes of the bitstring GA are now
  `MHL::BitString` objects, with the same semantics as the gem's `BitString`
  for its commonly used methods (`to_s`, `to_i`, `length`, `[]`, `[]=`,
  `each`, `population`, `&`, `|`, `^`, `~`, `mask` and `==`), plus working
  `eql?` and `hash`. Code that refers to the top-level `BitString` class
  (e.g., a custom `random_func:`) must use `MHL::BitString`, or add the
  `bitstring` gem to its own dependencies (its objects still work with the
  GA). Loading ruby-mhl no longer prints Ruby warnings.
- The logger options (`logger:`, `log_level:` and `quiet:`) are handled by
  one module, `MHL::Logging`, shared by all the solvers, instead of a copy of
  the same code in each one.
- `MultiSwarmQPSOSolver` now honors `concurrent: true` (it always evaluated
  sequentially), and evaluates all the particles of an iteration, and the
  attractors re-evaluated to detect changes, in a single batch.

## 0.4.2 (2026-12-10)

### Changed

- The gem now contains only the library and its documentation (`lib/`,
  `README.md`, `CHANGELOG.md` and `LICENSE`): tests, CI configuration and
  development tools are no longer packaged.
- README: the dead Code Climate badge was removed, and the description of
  parallel evaluation was updated (threads with `concurrent: true`, child
  processes with `processes: N`), replacing the outdated recommendation to use
  JRuby.

## 0.4.1 (2026-12-10)

### Fixed

- With concurrent evaluation (`concurrent: true`), the exceptions raised by
  the objective function were silently ignored: the solvers went on with
  unevaluated members and failed later with misleading errors (or, in the
  case of `GreyWolfSolver`, with `nil` fitness values). They are now raised
  by `solve` (see the new `ConcurrentEvaluation` module).
- `GreyWolfSolver` failed without a logger.

### Changed

- Ruby 3.3 or later is now required: Ruby 3.2 reached its end of life in
  March 2026, and sus (now used for testing) requires Ruby 3.3.
- Continuous integration uses `actions/checkout` v7.
- The test suite was migrated from minitest to sus: tests are in
  `test/mhl/*.rb`, and run with `bundle exec sus` (or `bundle exec rake
  test`).

## 0.4.0 (2026-12-10)

### Added

- Multi-objective optimization (by Filippo Poltronieri), with all objectives
  minimized:
  - `NSGA2Solver`, an implementation of NSGA-II with SBX crossover and
    polynomial mutation;
  - `MOEADSolver`, an implementation of MOEA/D with Tchebycheff
    scalarization;
  - `RandomSearchSolver`, a multi-objective random search that keeps an
    archive of non-dominated solutions, as a baseline with the same
    interface;
  - `DominanceUtils` (fast non-dominated sorting, crowding distance) and
    `GeneticOperatorsUtils` (SBX, polynomial mutation), reusable by other
    solvers;
  - reproducible runs through the `seed:` (or `random:`) option;
  - evaluation in N child processes (`processes: N` option of `solve`,
    implemented by `ParallelEvaluation`), so CPU-bound objective functions
    run in parallel despite the GVL.
- `GreyWolfSolver`, an implementation of the Grey Wolf Optimizer (by Filippo
  Poltronieri).
- `extra/benchmark`, a script comparing PSO, QPSO, multi-swarm QPSO, GA and GWO
  on classical continuous test functions (by Filippo Poltronieri).
- `best_positions` reader in the GA, QPSO, multi-swarm QPSO and GWO solvers,
  with the best fitness after each iteration, and in the NSGA-II and MOEA/D
  solvers, with the size of the Pareto front after each generation (by
  Filippo Poltronieri).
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
  ActiveSupport (by Filippo Poltronieri).
- `ChargedSwarm` failed when converting particles to quantum particles, and
  particle attractors could be corrupted by in-place changes of the
  particle position (by Filippo Poltronieri).
- `BitstringGenotypeSpace` failed to generate random bitstrings, and now
  provides default mutation and recombination thresholds (by Filippo
  Poltronieri).
- `MultiSwarmQPSOSolver` failed without a logger (by Filippo Poltronieri).

### Changed

- `MultiSwarmQPSOSolver` was reworked following Blackwell and Branke (2004,
  2006) and Blackwell, Branke and Li (2008): it uses charged swarms, with
  exclusion, anti-convergence, a bounded number of swarms, and change
  detection (by Filippo Poltronieri).
- `GeneticAlgorithmSolver` logs the overall best individual instead of the
  best individual of the current generation (by Filippo Poltronieri).
- Ruby 3.2 or later is now required, and Ruby 4.0 is supported.
- `logger` (`>= 1.5`) is now an explicit dependency, as it is no longer a
  default gem since Ruby 4.0.
- The `erv` dependency was updated to `~> 0.4.0`, and the `concurrent-ruby`
  one to `~> 1.3`.
- Continuous integration moved from Travis CI to GitHub Actions.
- The test suite runs with minitest 6, has a bounded running time, and checks
  the quality of the solutions found.

## 0.3.0 and earlier

See the git history.
