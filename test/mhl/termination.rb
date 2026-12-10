# Without an exit condition, the solvers stop after max_iterations (default
# MHL::Termination::DEFAULT_MAX_ITERATIONS); with both, they stop when either
# is met.
describe MHL::Termination do
  let :constraints do
    { min: [-5.0, -5.0], max: [5.0, 5.0] }
  end

  let :sphere do
    ->(x) { -x.sum { |v| v**2 } }
  end

  let :two_objectives do
    ->(x) { [x[0]**2, (x[0] - 2)**2 + x[1]**2] }
  end

  # solver factories, with the number of evaluations of an iteration
  let :solvers do
    {
      'GA' => [->(opts) {
        MHL::GeneticAlgorithmSolver.new(
          population_size: 4, genotype_space_type: :real, recombination_probability: 0.5,
          genotype_space_conf: { dimensions: 2, recombination_type: :intermediate,
                                 constraints: Array.new(2) { { from: -5.0, to: 5.0 } } },
          seed: 1, **opts
        )
      }, sphere],
      'PSO' => [->(opts) { MHL::ParticleSwarmOptimizationSolver.new(swarm_size: 4, constraints: constraints, seed: 1, **opts) }, sphere],
      'QPSO' => [->(opts) { MHL::QuantumPSOSolver.new(swarm_size: 4, constraints: constraints, seed: 1, **opts) }, sphere],
      'multi-swarm QPSO' => [->(opts) { MHL::MultiSwarmQPSOSolver.new(num_swarms: 1, swarm_size: 4, constraints: constraints, seed: 1, **opts) }, sphere],
      'NSGA-II' => [->(opts) { MHL::NSGA2Solver.new(population_size: 4, num_objectives: 2, constraints: constraints, seed: 1, **opts) }, two_objectives],
      'MOEA/D' => [->(opts) { MHL::MOEADSolver.new(population_size: 4, neighborhood_size: 2, num_objectives: 2, constraints: constraints, seed: 1, **opts) }, two_objectives],
      'random search' => [->(opts) { MHL::RandomSearchSolver.new(population_size: 4, num_objectives: 2, constraints: constraints, seed: 1, **opts) }, two_objectives],
    }
  end

  # runs a solver and returns the number of iterations it ran
  def iterations(name, **opts)
    factory, func = solvers[name]
    solver = factory.call(opts)
    solver.solve(func)
    history = solver.respond_to?(:fitness_history) ? solver.fitness_history : solver.front_size_history
    history.size
  end

  ['GA', 'PSO', 'QPSO', 'multi-swarm QPSO', 'NSGA-II', 'MOEA/D', 'random search'].each do |name|
    it "#{name} stops after DEFAULT_MAX_ITERATIONS without an exit condition" do
      expect(iterations(name)).to be == MHL::Termination::DEFAULT_MAX_ITERATIONS
    end

    it "#{name} stops after max_iterations without an exit condition" do
      expect(iterations(name, max_iterations: 7)).to be == 7
    end

    it "#{name} stops at the first of max_iterations and the exit condition" do
      expect(iterations(name, max_iterations: 7, exit_condition: ->(iter, _) { iter >= 3 })).to be == 3
      expect(iterations(name, max_iterations: 3, exit_condition: ->(iter, _) { iter >= 7 })).to be == 3
    end

    it "#{name} follows the exit condition alone beyond DEFAULT_MAX_ITERATIONS" do
      limit = MHL::Termination::DEFAULT_MAX_ITERATIONS + 5
      expect(iterations(name, exit_condition: ->(iter, _) { iter >= limit })).to be == limit
    end

    it "#{name} rejects an invalid max_iterations" do
      expect { iterations(name, max_iterations: 0) }.to raise_exception(ArgumentError)
    end
  end
end
