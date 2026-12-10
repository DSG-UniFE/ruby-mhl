# ruby-mhl - A Ruby metaheuristics library

[![Gem Version](https://badge.fury.io/rb/mhl.svg)](https://badge.fury.io/rb/mhl)
[![Build Status](https://github.com/mtortonesi/ruby-mhl/actions/workflows/test.yml/badge.svg?branch=master)](https://github.com/mtortonesi/ruby-mhl/actions/workflows/test.yml)

ruby-mhl is a scientific library that provides a fairly large array of advanced
computational intelligence methods for continuous optimization solutions.

More specifically, ruby-mhl currently supports several implementations of
Genetic Algorithms (bitstring and integer vector genotype representations) and
Particle Swarm Optimization (constrained PSO, quantum-inspired PSO, and a
multi-swarm version of quantum-inspired PSO), extended with adaptation 
mechanisms to provide support for dynamic optimization problems. For
multi-objective problems, ruby-mhl provides NSGA-II, MOEA/D and a random
search baseline. All the solvers can be seeded for reproducible runs (see
below).

ruby-mhl was designed for _heavy duty_ target functions, whose evaluation
typically involves one or more long simulation runs, possibly defined on very
complex domains (or search spaces). To this end, ruby-mhl allows to evaluate
the target function in parallel:

* with `concurrent: true`, the solvers evaluate it in multiple threads. This
  speeds up target functions that spend most of their time waiting (e.g., for
  an external simulator), but not CPU-bound Ruby code, as the standard Ruby
  interpreter runs Ruby code in one thread at a time;
* with `processes: N`, the solvers evaluate it in N child processes, so
  CPU-bound target functions run in parallel on all the cores of the
  processor (this requires `fork`, which is not available on Windows and
  JRuby). If both are given, `processes:` has priority.

For instance:

```ruby
solver.solve(func, processes: 8)
```

Each evaluation runs in its own child process, which adds an overhead of a
few milliseconds: evaluation in processes pays off for target functions that
take much longer than that (e.g., simulations). The target function must be
fork safe, and only its return value comes back from the child process: any
other change it makes in memory is lost. An exception it raises is raised
again by `solve` (as `MHL::ParallelEvaluation::ChildError`). The solvers count
the evaluations of the target function in their `evaluations` attribute, and
`MHL::Dynamic::DynamicSolver#optimize` accepts the same `concurrent:` and
`processes:` options.

All the solvers accept a `seed:` (an integer) or `random:` (a `Random`
instance) option, which makes their runs reproducible: every random choice of
the solver comes from that generator, so the same seed and the same
(deterministic) target function give the same result, also when the target
function is evaluated with threads or in child processes. The solvers never
use Ruby's global generator, so a target function that calls `srand` (e.g., a
simulator seeding its own runs) does not affect the search. For instance:

```ruby
solver = MHL::QuantumPSOSolver.new(constraints: { min: [-10, -10], max: [10, 10] },
                                   exit_condition: ->(iter, _best) { iter >= 100 },
                                   seed: 42)
```

`MHL::Dynamic::DynamicSolver` passes its `random:` generator to the solvers
it runs, so it is reproducible as well.

The single-objective solvers maximize the target function, and `solve`
returns a hash with the best position found (`position:`) and its value
(`fitness:`). The same hash is passed to the exit condition, with the
iteration number. For compatibility with previous versions, the GA result
also has `genotype:` (the same as `position:`), and the PSO solvers results
also have `height:` (the same as `fitness:`).

The search stops when the `exit_condition:` returns true, or after
`max_iterations:` iterations (default 1000), whichever comes first; without
an exit condition, only `max_iterations:` applies. (`GreyWolfSolver` stops
after its `iterations:`, default 100, which also set the pace of its
search.)

After a run, `fitness_history` holds the best fitness found after each
iteration (in the multi-objective solvers, `front_size_history` holds the size
of the Pareto front).


## Installation

ruby-mhl requires Ruby 3.3 or later.

### Stable version (recommended)

You can get the stable version of ruby-mhl by installing the mhl gem from
RubyGems:

    gem install mhl

or by adding:

```ruby
gem 'mhl'
```

to your application's Gemfile and running:

    bundle install

### Development version

If you want to try the development version of ruby-mhl, instead, just place
this line:

```ruby
gem 'mhl', git: 'https://github.com/mtortonesi/ruby-mhl.git'
```

in your Gemfile and run:

    bundle install


## Genetic Algorithm (GA)

ruby-mhl provides a GA solver capable of working with the traditional
bitstring chromosome representation, an integer vector representation, or a
real vector representation.

With the bitstring representation (`genotype_space_type: :bitstring`), the
target function receives `MHL::BitString` objects, whose bit 0 is the least
significant one (the last character of `to_s`): for instance, `g.to_s`,
`g.to_i`, `g[i]` (0 or 1), `g.each` and `g.population(1)` (the number of
ones).

#### Example: Solving the parabola function with a integer vector GA

Here is an example demonstrating how to find the argument that minimizes the
2-dimension parabola _f(x) = x<sub>1</sub><sup>2</sup> +
x<sub>2</sub><sup>2</sup>_ equation with a genetic algorithm:

```ruby
require 'mhl'

solver = MHL::GeneticAlgorithmSolver.new(
  population_size: 80,
  genotype_space_type: :integer,
  mutation_probability: 0.5,
  recombination_probability: 0.5,
  genotype_space_conf: {
    dimensions: 2,
    recombination_type: :intermediate,
    random_func: lambda { Array.new(2) { rand(100) } }
  },
  exit_condition: lambda {|generation,best| best[:fitness] == 0}
)
solver.solve(Proc.new{|x| -(x[0] ** 2 + x[1] ** 2) })
```

#### Mutation strength

`mutation_strength` is a number that grows with the size of the mutations,
whatever the genotype:

* integer genotypes (with the default `:delta` mutation): the mean change of
  a mutated gene, `1 / mutation_probability` (mutation deltas follow a
  geometric distribution [TORTONESI16], so the **higher** the
  `mutation_probability`, the **smaller** the mutations);
* real genotypes: the mean fraction of the distance from a bound covered by
  power mutation [DEEP07] (default 1/11; set it with `mutation_strength:` in
  `genotype_space_conf`);
* bitstring genotypes: the probability of flipping each bit
  (`mutation_threshold:` in `genotype_space_conf`).

It can be changed during the search, e.g. by a controller (the `controller:`
option, called at the end of every generation).

`MHL::RechenbergController` adapts it with the 1/5 success rule, which
Rechenberg derived for evolution strategies [RECHENBERG73] and Schwefel
generalized [SCHWEFEL81] (see also [EIBEN15]): if more than 1/5 of the
recent mutations succeed, it increases the mutation strength; if fewer, it
decreases it; if exactly 1/5, it leaves it unchanged. By default, it looks at
windows of 5 generations, and changes the strength by a factor of 1.1:
`MHL::RechenbergController.new(generations, threshold, factor: f)` changes
these values (Schwefel's classic factor is 1 / 0.817, about 1.22).

The rule may look backwards: why mutate more when the search is going well,
and less when it stagnates? Because the success rate tells whether the steps
have the right size. Small steps around a good solution succeed often, but
gain little each time: many successes mean that the steps are too timid. Large
steps mostly overshoot and fail: few successes mean that the steps are too
large. Rechenberg showed that, on his model problems, progress is fastest at
a success rate of about 1/5, and the rule steers the step size towards it.
The opposite logic (mutating more after a stagnation) enlarges the steps
exactly when they are already too large to succeed: with a real-valued GA (10
dimensions, 300 generations, mean of 20 seeds), the 1/5 rule improved the
results on the sphere, Rastrigin and Ackley functions, while the opposite
logic made them worse than with no controller on all three, including the
multimodal ones.

In evolution strategies, a mutation succeeds if the offspring is better than
its parent. A GA, with a population and recombination, has no such one-to-one
relation, so the controller measures success in a coarser way: a generation
succeeds if it improves the best fitness found so far, and the success rate
is the fraction of successful generations in the window. This also counts
the improvements due to recombination, and with a window of 5 generations
the success rate can only be 0, 1/5, 2/5, and so on.

```ruby
solver = MHL::GeneticAlgorithmSolver.new(
  population_size: 40,
  genotype_space_type: :real,
  recombination_probability: 0.5,
  genotype_space_conf: {
    dimensions: 2,
    recombination_type: :intermediate,
    constraints: Array.new(2) { { from: -100.0, to: 100.0 } },
  },
  controller: MHL::RechenbergController.new,
  max_iterations: 200,
)
```


## Particle Swarm Optimization (PSO)

ruby-mhl implements the constrained version of PSO, defined by equation 4.30 of
[SUN11], which we report here for full clarity. The velocity and position
update equation for particle _i_ are:

<!--
```latex
\begin{aligned}
    V_{i,j}(t+1) =& \; \chi [ V_{i,j}(t) + \\
                  & \quad C_1 * r_{i,j}(t) * (P_{i,j}(t) - X_{i,j}(t)) + \\
                  & \quad C_2 * R_{i,j}(t) * (G_j(t) - X_{i,j}(t)) ] \\
    X_{i,j}(t+1) =& \; X_{i,j}(t) + V_{i,j}(t+1)
\end{aligned}
```
-->

![Movement equations for Constrained PSO](http://mathurl.com/z9zxe8q.png)

In which _X<sub>i</sub>(t) = (X<sub>i,1</sub>(t), ..., X<sub>i,N</sub>(t))_ is
the particle location, whose components _X<sub>i,j</sub>(t)_ represent the
decision variables of the problem; _V<sub>i</sub>(t) = (V<sub>i,1</sub>(t),
..., V<sub>i,N</sub>(t))_ is a velocity vector which captures the movement of
the particle; _P<sub>i</sub>(t) = (P<sub>i,1</sub>(t), ...,
P<sub>i,N</sub>(t))_ is a _particle attractor_ representing the 'highest'
(best) position that the particle has encountered so far; _G(t)_ is the _swarm
attractor_, representing the 'highest' (best) position that the entire swarm
has encountered so far; _r<sub>i,j</sub>(t)_ and _R<sub>i,j</sub>(t)_ are
random sequences uniformly sampled in the (0,1) interval; and _C<sub>1</sub>_
and _C<sub>2</sub>_ are constants.

Note that, in order to guarantee convergence, we must have:

<!--
```latex
\begin{aligned}
    \phi =& C_1 + C_2 > 4\\
    \chi =& \frac{2}{\lvert 2-\phi-\sqrt{\phi^2-4\phi} \rvert}
\end{aligned}
```
-->

![Convergence criteria for Constrained PSO](http://mathurl.com/zjakqww.png)

As a result, by default ruby-mhl sets _C<sub>1</sub> = C<sub>2</sub> = 2.05_
and calculates &chi; accordingly (approximately 0.72984), which is considered
the best practice [BLACKWELL04]. For more information about this (much more
than you'll ever want to know, believe me) please refer to [CLERC02].

#### Example: Solving the parabola function with PSO

Here is an example demonstrating how to find the argument that minimizes the
2-dimension parabola _f(x) = x<sub>1</sub><sup>2</sup> +
x<sub>2</sub><sup>2</sup>_ equation with PSO:

```ruby
require 'mhl'

solver = MHL::ParticleSwarmOptimizationSolver.new(
  swarm_size: 40, # 40 is the default swarm size
  constraints: {
    min: [ -100, -100 ],
    max: [  100,  100 ],
  },
  exit_condition: lambda {|iteration,best| best[:fitness].abs < 0.001 },
)
solver.solve(Proc.new{|x| -(x[0] ** 2 + x[1] ** 2) })
```


## Quantum-Inspired Particle Swarm Optimization (QPSO)

Quantum-inspired PSO is another particularly interesting PSO variant. It aims
at simulating interactions between a group of humans by borrowing concepts
from (the uncertainty typical of) quantum mechanics.

ruby-mhl implements the Quantum-inspired version of PSO (QPSO), Type 2, as
defined by equation 4.82 of [SUN11], which we report here for full clarity.

<!--
```latex
\begin{equation}
\begin{aligned}
  C_j(t)       &= \frac{1}{M} \sum_{i=1}^{M} P_{i,j}(t) \\
  p_{i,j}(t)   &= \phi_{i,j}(t) P_{i,j}(t) + (1-\phi_{i,j}(t)) G_j(t) \\
  X_{i,j}(t+1) &= p_{i,j}(t) + \alpha \lvert X_{i,j}(t) - C_j(t) \rvert \ln \frac{1}{u_{i,j}(t+1)}
\end{aligned}
\end{equation}
```
-->

![Movement Equations for Quantum-inspired PSO](http://mathurl.com/jkw88ue.png)

where _P<sub>i</sub>(t)_ is the personal best of particle _i_; _C(t)_ is
the mean of the personal bests of all the particles in the swarm; _G(t)_ is the
swarm attractor; and _&phi;<sub>i,j</sub>(t)_ and _u<sub>i,j</sub>(t+1)_ are
sequences of random numbers uniformly distributed on the (0,1) interval.


#### Example: Solving the parabola function with QPSO

Here is an example demonstrating how to find the argument that minimizes the
2-dimension parabola _f(x) = x<sub>1</sub><sup>2</sup> +
x<sub>2</sub><sup>2</sup>_ equation with PSO:

```ruby
require 'mhl'

solver = MHL::QuantumPSOSolver.new(
  swarm_size: 40, # 40 is the default swarm size
  constraints: {
    min: [ -100, -100 ],
    max: [  100,  100 ],
  },
  exit_condition: lambda {|iteration,best| best[:fitness].abs < 0.001 },
)
solver.solve(Proc.new{|x| -(x[0] ** 2 + x[1] ** 2) })
```

The contraction-expansion coefficient can be set with the `alpha:` option,
either as a number or as a callable object receiving the iteration number
(e.g., `MHL::Dynamic::AlphaSchedule.new(alpha_start: 1.0, alpha_end: 0.5,
iterations: 100)` for a linearly decreasing alpha).


## Grey Wolf Optimizer (GWO)

The Grey Wolf Optimizer [MIRJALILI14] mimics the leadership hierarchy and
hunting behavior of grey wolves. At each iteration, the three wolves with the
highest fitness (alpha, beta and delta) lead the hunt: every wolf moves to
the mean of three positions, each one estimated from one of the leaders. A
coefficient decreasing linearly from 2 to 0 over the `iterations:` makes the
pack shift from exploration to exploitation.

Like the other single-objective solvers, `MHL::GreyWolfSolver` maximizes the
target function (before version 0.5.0, it minimized it).

#### Example: Solving the parabola function with GWO

```ruby
require 'mhl'

solver = MHL::GreyWolfSolver.new(
  population_size: 30,
  iterations: 200, # without an exit condition, the search stops here
  constraints: {
    min: [ -100, -100 ],
    max: [  100,  100 ],
  },
)
best = solver.solve(Proc.new{|x| -(x[0] ** 2 + x[1] ** 2) })
best[:position] # => close to [0, 0]
```

The pack has 30 wolves by default (`population_size:`, at least 4). The
number of dimensions is taken from the constraints (or given with
`dimensions:`); without constraints, the wolves start in [0, 1] along each
dimension and are not bounded. As in the other solvers, `max_iterations:`
limits the number of iterations also when an exit condition is given (and,
without `iterations:`, sets the pace of the search).


## Dynamic optimization

The `MHL::Dynamic` module helps solving sequences of related problems over
bounded integer vectors (e.g., the placement of components over a set of
nodes in consecutive time slots, each with its own workload) with either a GA
or QPSO:

* `IntegerProblem` describes the search space and maps integer vectors to/from
  QPSO positions;
* `DynamicSolver` solves one problem after another with the `:restart`,
  `:warm_start` or `:explore` strategies: warm start from the previous best
  solution, its perturbations, the solutions found for the most similar past
  environments (`SolutionMemory`) and random immigrants; change detection by
  re-evaluating the previous best (`ChangeDetector`); and, after a change, an
  exploration phase that turns into exploitation (`HypermutationController`
  for the GA, `AlphaSchedule` for QPSO);
* `ReconfigurationAwareObjective` adds to the objective the weighted cost of
  the operations needed to move from the previous solution to a candidate
  one, as in the dynamic placement model of Agostini, de Queiroz, Iori and
  Lancellotti (SoftCOM 2025).

```ruby
require 'mhl'

problem = MHL::Dynamic::IntegerProblem.new(lower: Array.new(10, 0), upper: Array.new(10, 2))
solver = MHL::Dynamic::DynamicSolver.new(problem: problem, algorithm: :ga, strategy: :explore,
                                         population_size: 40, iterations: 100,
                                         memory: MHL::Dynamic::SolutionMemory.new)
workloads.each do |workload|
  objective = MHL::Dynamic::ReconfigurationAwareObjective.new(
    base: ->(x) { -cost(x, workload) },
    reconfiguration: ->(prev, x) { { migrations: prev.zip(x).count {|a,b| a != b } } },
    weights: { migrations: 1.0 },
    previous: solver.best)
  result = solver.optimize(objective, environment: workload)
  puts result.solution.inspect, result.fitness
end
```

The integer GA now also supports uniform recombination
(`recombination_type: :uniform`), random resetting mutation
(`mutation_type: :reset`), a per-gene mutation rate (`mutation_rate:`, which
can be changed at run time), elitism (`elitism:`) and partial start
populations.


## Multi-objective optimization

The multi-objective solvers minimize a vector of objectives and return an
approximation of the Pareto front: the set of non-dominated solutions, each
represented as `{ variables: [...], objectives: [...] }`. The objective
function receives a solution vector and returns an array of objective values;
to maximize an objective, negate it. All three solvers share the same
interface:

| Solver | Class | Method |
|---|---|---|
| NSGA-II | `MHL::NSGA2Solver` | non-dominated sorting and crowding distance [DEB02] |
| MOEA/D | `MHL::MOEADSolver` | decomposition into scalar subproblems with Tchebycheff scalarization [ZHLI07] |
| Random search | `MHL::RandomSearchSolver` | uniform sampling with an archive of the non-dominated solutions (baseline) |

Common options:

- `constraints`: `{ min: [...], max: [...] }`, the bounds of each variable.
- `num_objectives`: the number of objectives (at least 2).
- `population_size`: the population size (NSGA-II: even, default 40; MOEA/D:
  the desired number of weight vectors, default 100; random search: the
  points sampled per iteration, default 40).
- `exit_condition`: a callable that receives the generation (or iteration)
  number and the current Pareto front, and returns true to stop.
- `seed` (integer) or `random` (a `Random` instance): makes the run
  reproducible (see below).
- `start_population` (NSGA-II, MOEA/D) or `random_position_func`: custom
  initial points.
- `logger`, `log_level`, `quiet`: logging.

`solve(func, concurrent: true)` evaluates the population concurrently with
threads, as for the other solvers: useful when the objective function waits
on I/O. For CPU-bound objective functions (e.g. a simulator), the global VM
lock keeps threads from running in parallel; `solve(func, processes: N)`
instead evaluates each population in N child processes (fork, where
available), one per individual and at most N at a time, and collects the
objectives in the original order. The objective function must be fork safe;
changes it makes in memory are lost when the child exits, only its return
value comes back, and an exception it raises is raised again in the caller
(`MHL::ParallelEvaluation::ChildError`). NSGA-II and the random search
evaluate all their populations this way; MOEA/D only the initial one, as it
evaluates each child as soon as it is generated.

NSGA-II and MOEA/D use Simulated Binary Crossover (SBX) and polynomial
mutation [DEB02], with options `eta_c` and `eta_m` (distribution indexes,
default 20), `crossover_probability` (default 0.9 for NSGA-II, 1.0 for
MOEA/D) and `mutation_probability` (default 1 / number of variables).
MOEA/D also takes `neighborhood_size` (T in [ZHLI07], default 20). With m
objectives, MOEA/D generates its weight vectors with the Das and Dennis
method [DAS98], so the actual population is the largest number of vectors
C(H+m-1, m-1) not above `population_size` (e.g. 66 for 3 objectives and a
desired size of 70). MOEA/D's Tchebycheff scalarization works on the raw
objective values: scale the objectives to comparable ranges if they differ
by orders of magnitude.

### Reproducible runs

With `seed:` (or `random:`), every random choice of the solver (initial
population, crossover, mutation, tournament selection, neighbor selection,
random sampling) comes from one `Random` generator, so the same seed and the
same objective function give the same Pareto front, also with concurrent
evaluation or evaluation in processes (the random choices stay in the
caller). The solver does not use Ruby's global generator, so a target
function that calls `srand` (e.g. a simulator seeding its own runs) does not
affect the search. A `random_position_func`, if given, is called as is: make
it use a seeded generator too. Without a seed the solvers behave as in
previous versions (`SecureRandom` and `Kernel#rand`).

For a stochastic algorithm, report several runs with different seeds (e.g.
the mean and standard deviation of a quality indicator such as the
hypervolume); the seed makes each run repeatable.

### Comparing solvers with the same budget

NSGA-II evaluates 2 x `population_size` points in the first generation and
`population_size` in each following one; MOEA/D evaluates its population once
and then one new point per weight vector per generation; random search
evaluates `population_size` points per iteration. So G generations of
NSGA-II with population N (N x (G + 1) evaluations) match G + 1 iterations
of random search with population N, and G generations of MOEA/D with N
weight vectors.

#### Example: ZDT1 with NSGA-II, MOEA/D and random search

ZDT1 is a standard bi-objective test problem [DEB02], whose Pareto front is
_f<sub>2</sub> = 1 - sqrt(f<sub>1</sub>)_:

```ruby
require 'mhl'

zdt1 = lambda do |x|
  g = 1.0 + 9.0 * x[1..].sum / (x.size - 1)
  [x[0], g * (1.0 - Math.sqrt(x[0] / g))]
end

constraints = { min: Array.new(10, 0.0), max: Array.new(10, 1.0) }

nsga2 = MHL::NSGA2Solver.new(
  population_size: 40, num_objectives: 2, constraints: constraints, seed: 42,
  exit_condition: ->(generation, _front) { generation >= 50 }
)
moead = MHL::MOEADSolver.new(
  population_size: 40, neighborhood_size: 10, num_objectives: 2,
  constraints: constraints, seed: 42,
  exit_condition: ->(generation, _front) { generation >= 50 }
)
random = MHL::RandomSearchSolver.new(
  population_size: 40, num_objectives: 2, constraints: constraints, seed: 42,
  exit_condition: ->(iteration, _archive) { iteration >= 51 }
)

[nsga2, moead, random].each do |solver|
  front = solver.solve(zdt1)
  puts "#{solver.class}: #{front.size} non-dominated solutions"
end
```


## License

MIT


## Publications

ruby-mhl was used in the following scientific publications:

[TORTONESI16] M. Tortonesi, L. Foschini, "Business-driven Service Placement for
Highly Dynamic and Distributed Cloud Systems", IEEE Transactions on Cloud
Computing, 2016 (in print).

[TORTONESI15] M.Tortonesi, "Exploring Continuous Optimization Solutions for
Business-driven IT Managment Problems", in Proceedings of the 14th
IFIP/IEEE Integrated Network Management Symposium (IM 2015) - Short papers
track, 11-15 May 2015, Ottawa, Canada.

[GRABARNIK14] G. Grabarnik, L. Shwartz, M. Tortonesi, "Business-Driven
Optimization of Component Placement for Complex Services in Federated Clouds",
in Proceedings of the 14th IEEE/IFIP Network Operations and Management
Symposium (NOMS 2014) - Mini-conference track, 5-9 May 2014, Krakow, Poland.

[FOSCHINI13] L. Foschini, M. Tortonesi, "Adaptive and Business-driven Service
Placement in Federated Cloud Computing Environments", in Proceedings of the 8th
IFIP/IEEE International Workshop on Business-driven IT Management (BDIM 2013),
27 May 2013, Ghent, Belgium.

If you are interested in ruby-mhl, please consider reading and citing them.


## Acknowledgements

The research work that led to the development of ruby-mhl was supported in part by
the [DICET - INMOTO - ORganization of Cultural HEritage for Smart
Tourism and Real-time Accessibility (OR.C.HE.S.T.R.A.)](http://www.ponrec.it/open-data/progetti/scheda-progetto?ProgettoID=5835)
project, funded by the Italian Ministry of University and Research on Axis II
of the National operative programme (PON) for Research and Competitiveness
2007-13 within the call 'Smart Cities and Communities and Social Innovation'
(D.D. n.84/Ric., 2 March 2012).


## References

[MUHLENBEIN93] H. Mühlenbein, D. Schlierkamp-Voosen, "Predictive Models for the
Breeder Genetic Algorithm - I. Continuous Parameter Optimization", Journal of
Evolutionary Computation, Vol. 1, No. 1, pp. 25-49, March 1993.

[SUN11] J. Sun, C.-H. Lai, X.-J. Wu, "Particle Swarm Optimisation: Classical
and Quantum Perspectives", CRC Press, 2011.

[CLERC02] M. Clerc, J. Kennedy, "The particle swarm - explosion,
stability, and convergence in a multidimensional complex space", IEEE
Transactions on Evolutionary Computation, Vol. 6, No. 1, pp. 58-73,
2002, DOI: 10.1109/4235.985692

[BLACKWELL04] T. Blackwell, J. Branke, "Multi-swarm Optimization in
Dynamic Environments", Applications of Evolutionary Computing, pp. 489-500,
Springer, 2004. DOI: 10.1007/978-3-540-24653-4\_50

[REZAEEJORDEHI13] A. Rezaee Jordehi, J. Jasni, "Parameter selection in particle
swarm optimisation: a survey", Journal of Experimental & Theoretical Artificial
Intelligence, Vol. 25, No. 4, pp. 527-542, 2013. DOI: 10.1080/0952813X.2013.782348

[CLERC12] M. Clerc, "Standard Particle Swarm Optimisation - From 2006 to 2011",
available at: [http://clerc.maurice.free.fr/pso/SPSO\_descriptions.pdf](http://clerc.maurice.free.fr/pso/SPSO_descriptions.pdf)

[LUKE15] S. Luke, "Essentials of Metaheuristics", 2nd Edition, available at:
[https://cs.gmu.edu/~sean/book/metaheuristics/](https://cs.gmu.edu/~sean/book/metaheuristics/),
Online Version 2.2, October 2015.

[DEB02] K. Deb, A. Pratap, S. Agarwal, T. Meyarivan, "A Fast and Elitist
Multiobjective Genetic Algorithm: NSGA-II", IEEE Transactions on Evolutionary
Computation, Vol. 6, No. 2, pp. 182-197, April 2002.

[ZHLI07] Q. Zhang, H. Li, "MOEA/D: A Multiobjective Evolutionary Algorithm
Based on Decomposition", IEEE Transactions on Evolutionary Computation,
Vol. 11, No. 6, pp. 712-731, December 2007.

[DAS98] I. Das, J. E. Dennis, "Normal-Boundary Intersection: A New Method for
Generating the Pareto Surface in Nonlinear Multicriteria Optimization
Problems", SIAM Journal on Optimization, Vol. 8, No. 3, pp. 631-657, 1998.

[DEEP07] K. Deep, M. Thakur, "A new mutation operator for real coded genetic
algorithms", Applied Mathematics and Computation, Vol. 193, No. 1, pp. 211-230,
October 2007.

[RECHENBERG73] I. Rechenberg, "Evolutionsstrategie: Optimierung technischer
Systeme nach Prinzipien der biologischen Evolution", Frommann-Holzboog,
Stuttgart, 1973.

[SCHWEFEL81] H.-P. Schwefel, "Numerical Optimization of Computer Models",
John Wiley & Sons, Chichester, 1981.

[EIBEN15] A. E. Eiben, J. E. Smith, "Introduction to Evolutionary Computing",
2nd Edition, Natural Computing Series, Springer, 2015.

[COBB90] H. G. Cobb, "An Investigation into the Use of Hypermutation as an
Adaptive Operator in Genetic Algorithms Having Continuous, Time-Dependent
Nonstationary Environments", NRL Memorandum Report 6760, Naval Research
Laboratory, 1990.

[BRANKE99] J. Branke, "Memory enhanced evolutionary algorithms for changing
optimization problems", in Proceedings of the 1999 Congress on Evolutionary
Computation (CEC 99), Vol. 3, pp. 1875-1882, 1999.

[MORRISON04] R. W. Morrison, "Designing Evolutionary Algorithms for Dynamic
Environments", Natural Computing Series, Springer, 2004.

[MIRJALILI14] S. Mirjalili, S. M. Mirjalili, A. Lewis, "Grey Wolf Optimizer",
Advances in Engineering Software, Vol. 69, pp. 46-61, March 2014,
DOI: 10.1016/j.advengsoft.2013.12.007

[NGUYEN12] T. T. Nguyen, S. Yang, J. Branke, "Evolutionary dynamic
optimization: A survey of the state of the art", Swarm and Evolutionary
Computation, Vol. 6, pp. 1-24, 2012. DOI: 10.1016/j.swevo.2012.05.001

[AGOSTINI25] D. Agostini, T. A. de Queiroz, M. Iori, R. Lancellotti, "A
comparison of static and dynamic micro-service placement strategies for edge
computing", in Proceedings of the International Conference on Software,
Telecommunications and Computer Networks (SoftCOM 2025), 2025.
