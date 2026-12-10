# The single-objective solvers accept seed: (or random:), a single generator
# used for every random choice: with the same seed (and a deterministic target
# function), two runs give the same result, also when the target function is
# evaluated with threads or in child processes.
describe 'single-objective solvers with a seed' do
  let :constraints do
    { min: [-5.0, -5.0, -5.0], max: [5.0, 5.0, 5.0] }
  end

  # negative sphere function (bitstring genotypes: number of ones)
  let :sphere do
    ->(x) { -x.sum { |v| v**2 } }
  end

  let :ones do
    ->(g) { g.to_s.count('1') }
  end

  let :solvers do
    {
      'GA (integer)' => lambda { |opts|
        MHL::GeneticAlgorithmSolver.new(
          population_size: 20, genotype_space_type: :integer,
          mutation_probability: 0.5, recombination_probability: 0.5,
          genotype_space_conf: {
            dimensions: 3, recombination_type: :intermediate,
            constraints: Array.new(3) { { from: -5, to: 5 } },
          },
          exit_condition: ->(gen, _best) { gen >= 10 }, quiet: true, **opts
        )
      },
      'GA (real)' => lambda { |opts|
        MHL::GeneticAlgorithmSolver.new(
          population_size: 20, genotype_space_type: :real,
          recombination_probability: 0.5,
          genotype_space_conf: {
            dimensions: 3, recombination_type: :intermediate,
            constraints: Array.new(3) { { from: -5.0, to: 5.0 } },
          },
          exit_condition: ->(gen, _best) { gen >= 10 }, quiet: true, **opts
        )
      },
      'GA (bitstring)' => lambda { |opts|
        MHL::GeneticAlgorithmSolver.new(
          population_size: 20, genotype_space_type: :bitstring,
          mutation_threshold: 0.5, recombination_threshold: 0.5,
          genotype_space_conf: { bitstring_length: 32 },
          exit_condition: ->(gen, _best) { gen >= 10 }, quiet: true, **opts
        )
      },
      'PSO' => lambda { |opts|
        MHL::ParticleSwarmOptimizationSolver.new(
          swarm_size: 20, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 10 }, **opts
        )
      },
      'QPSO' => lambda { |opts|
        MHL::QuantumPSOSolver.new(
          swarm_size: 20, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 10 }, **opts
        )
      },
      'multi-swarm QPSO' => lambda { |opts|
        MHL::MultiSwarmQPSOSolver.new(
          num_swarms: 3, swarm_size: 6, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 10 }, **opts
        )
      },
      'GWO' => lambda { |opts|
        MHL::GreyWolfSolver.new(
          population_size: 20, dimensions: 3, iterations: 10, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 10 }, **opts
        )
      },
    }
  end

  # runs a solver and returns its result together with the history of the best
  # values, to compare whole runs and not only their final result
  def run(name, opts, params = {}, reseed: false)
    solver = solvers[name].call(opts)
    func = name == 'GA (bitstring)' ? ones : sphere
    # a target function that seeds Ruby's global generator (e.g., a simulator
    # seeding its own runs)
    if reseed
      base = func
      func = ->(x) { srand(1); base.call(x) }
    end
    result = solver.solve(func, params)
    if name == 'GA (bitstring)'
      result = result.merge(genotype: result[:genotype].to_s, position: result[:position].to_s)
    end
    [result, solver.fitness_history].inspect
  end

  ['GA (integer)', 'GA (real)', 'GA (bitstring)', 'PSO', 'QPSO', 'multi-swarm QPSO', 'GWO'].each do |name|
    it "#{name}: the same seed gives the same run" do
      expect(run(name, { seed: 42 })).to be == run(name, { seed: 42 })
    end

    it "#{name}: different seeds give different runs" do
      expect(run(name, { seed: 1 })).not.to be == run(name, { seed: 2 })
    end

    it "#{name}: a Random instance can be passed instead of a seed" do
      expect(run(name, { random: Random.new(7) })).to be == run(name, { seed: 7 })
    end

    it "#{name}: an unseeded run does not use Ruby's global generator" do
      srand(5)
      expected = rand
      srand(5)
      run(name, {})
      expect(rand).to be == expected
    end

    it "#{name}: a target function calling srand does not affect the search" do
      expect(run(name, { seed: 42 }, reseed: true)).to be == run(name, { seed: 42 })
      # without a seed, runs must still differ
      expect(run(name, {}, reseed: true)).not.to be == run(name, {}, reseed: true)
    end

    it "#{name}: the same seed gives the same run with threads and child processes" do
      skip 'fork not available' unless MHL::ParallelEvaluation.available?

      sequential = run(name, { seed: 42 })
      expect(run(name, { seed: 42 }, { concurrent: true })).to be == sequential
      expect(run(name, { seed: 42 }, { processes: 3 })).to be == sequential
    end
  end
end

describe MHL::Dynamic::DynamicSolver do
  let :problem do
    MHL::Dynamic::IntegerProblem.new(lower: Array.new(8, 0), upper: Array.new(8, 2))
  end

  [:ga, :qpso].each do |algorithm|
    it "should give the same results with the same random generator (#{algorithm})" do
      runs = Array.new(2) do
        solver = MHL::Dynamic::DynamicSolver.new(problem: problem, algorithm: algorithm,
                                                 strategy: :explore, population_size: 10,
                                                 iterations: 8, random: Random.new(5))
        targets = [[0, 1, 2, 0, 1, 2, 0, 1], [2, 1, 0, 2, 1, 0, 2, 1]]
        targets.map do |target|
          result = solver.optimize(->(x) { -x.zip(target).sum { |a, b| (a - b).abs } })
          [result.solution, result.fitness, result.evaluations]
        end
      end
      expect(runs[0]).to be == runs[1]
    end
  end
end
