# The solvers record the best fitness (single-objective solvers) or the size
# of the Pareto front (multi-objective solvers) after each iteration of the
# last run. best_positions is the deprecated name of this history.
describe 'the history of the solvers' do
  let :constraints do
    { min: [-5.0, -5.0], max: [5.0, 5.0] }
  end

  let :exit do
    ->(iter, _) { iter >= 4 }
  end

  let :single_objective do
    {
      'GA' => -> {
        MHL::GeneticAlgorithmSolver.new(
          population_size: 10, genotype_space_type: :real, recombination_probability: 0.5,
          genotype_space_conf: { dimensions: 2, recombination_type: :intermediate,
                                 constraints: Array.new(2) { { from: -5.0, to: 5.0 } } },
          exit_condition: exit, seed: 1
        )
      },
      'PSO' => -> { MHL::ParticleSwarmOptimizationSolver.new(swarm_size: 10, constraints: constraints, exit_condition: exit, seed: 1) },
      'QPSO' => -> { MHL::QuantumPSOSolver.new(swarm_size: 10, constraints: constraints, exit_condition: exit, seed: 1) },
      'multi-swarm QPSO' => -> { MHL::MultiSwarmQPSOSolver.new(num_swarms: 2, swarm_size: 6, constraints: constraints, exit_condition: exit, seed: 1) },
      'GWO' => -> { MHL::GreyWolfSolver.new(population_size: 10, constraints: constraints, exit_condition: exit, seed: 1) },
    }
  end

  let :multi_objective do
    {
      'NSGA-II' => -> { MHL::NSGA2Solver.new(population_size: 10, num_objectives: 2, constraints: constraints, exit_condition: exit, seed: 1) },
      'MOEA/D' => -> { MHL::MOEADSolver.new(population_size: 10, neighborhood_size: 5, num_objectives: 2, constraints: constraints, exit_condition: exit, seed: 1) },
      'random search' => -> { MHL::RandomSearchSolver.new(population_size: 10, num_objectives: 2, constraints: constraints, exit_condition: exit, seed: 1) },
    }
  end

  let :sphere do
    ->(x) { -x.sum { |v| v**2 } }
  end

  let :two_objectives do
    ->(x) { [x[0]**2, (x[0] - 2)**2 + x[1]**2] }
  end

  # calls best_positions, and returns its value and the deprecation warnings
  def call_best_positions(solver)
    warnings = []
    previous = Warning[:deprecated]
    Warning[:deprecated] = true
    original = Warning.method(:warn)
    Warning.singleton_class.define_method(:warn) { |msg, **| warnings << msg }
    value = solver.best_positions
    [value, warnings]
  ensure
    Warning.singleton_class.define_method(:warn, original)
    Warning[:deprecated] = previous
  end

  ['GA', 'PSO', 'QPSO', 'multi-swarm QPSO', 'GWO'].each do |name|
    it "#{name} records the best fitness after each iteration of the last run" do
      solver = single_objective[name].call
      result = solver.solve(sphere)
      history = solver.fitness_history
      expect(history.last).to be == result[:fitness]
      history.each_cons(2) { |a, b| expect(b).to be >= a }

      # the history is reset by every run
      solver.solve(sphere)
      expect(solver.fitness_history.size).to be == history.size
    end

    it "#{name} has an empty history before the first run" do
      expect(single_objective[name].call.fitness_history).to be == []
    end

    it "#{name} keeps best_positions as a deprecated name" do
      solver = single_objective[name].call
      solver.solve(sphere)
      value, warnings = call_best_positions(solver)
      expect(value).to be == solver.fitness_history
      expect(warnings.size).to be == 1
      expect(warnings.first).to be =~ /best_positions is deprecated: use fitness_history/
    end
  end

  ['NSGA-II', 'MOEA/D', 'random search'].each do |name|
    it "#{name} records the size of the Pareto front after each iteration of the last run" do
      solver = multi_objective[name].call
      front = solver.solve(two_objectives)
      expect(solver.front_size_history.size).to be == 4
      expect(solver.front_size_history.last).to be == front.size

      solver.solve(two_objectives)
      expect(solver.front_size_history.size).to be == 4
    end

    it "#{name} has an empty history before the first run" do
      expect(multi_objective[name].call.front_size_history).to be == []
    end

    it "#{name} keeps best_positions as a deprecated name" do
      solver = multi_objective[name].call
      solver.solve(two_objectives)
      value, warnings = call_best_positions(solver)
      expect(value).to be == solver.front_size_history
      expect(warnings.first).to be =~ /use front_size_history/
    end
  end
end
