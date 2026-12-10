describe MHL::ConcurrentEvaluation do
  it 'should return the values of the block in the original order' do
    expect(MHL::ConcurrentEvaluation.map((1..20).to_a) { |x| x * 2 }).to be == (1..20).map { |x| x * 2 }
  end

  it 'should raise in the caller the exception raised by the block' do
    expect do
      MHL::ConcurrentEvaluation.map((1..10).to_a) { |x| x == 7 ? raise(ArgumentError, 'boom') : x }
    end.to raise_exception(ArgumentError, message: be == 'boom')
  end

  it 'should wait for all the evaluations to finish before raising' do
    finished = Queue.new
    expect do
      MHL::ConcurrentEvaluation.map((1..4).to_a) do |x|
        raise ArgumentError, 'boom' if x == 1

        sleep 0.05
        finished << x
      end
    end.to raise_exception(ArgumentError)
    expect(finished.size).to be == 3
  end
end

# Every solver evaluating the objective function concurrently must report the
# exceptions it raises, instead of going on with unevaluated members.
describe 'solvers with concurrent evaluation' do
  let :failing_func do
    ->(_x) { raise ArgumentError, 'objective function failed' }
  end

  let :real_constraints do
    { min: [-5.0, -5.0], max: [5.0, 5.0] }
  end

  let :solvers do
    {
      'GA' => lambda {
        MHL::GeneticAlgorithmSolver.new(
          population_size: 10,
          genotype_space_type: :integer,
          mutation_probability: 0.5,
          recombination_probability: 0.5,
          genotype_space_conf: {
            dimensions: 2,
            recombination_type: :intermediate,
            constraints: [{ from: -5, to: 5 }, { from: -5, to: 5 }],
          },
          exit_condition: ->(gen, _best) { gen >= 2 },
          quiet: true,
        )
      },
      'PSO' => lambda {
        MHL::ParticleSwarmOptimizationSolver.new(
          swarm_size: 10, constraints: real_constraints,
          exit_condition: ->(iter, _best) { iter >= 2 },
        )
      },
      'QPSO' => lambda {
        MHL::QuantumPSOSolver.new(
          swarm_size: 10, constraints: real_constraints,
          exit_condition: ->(iter, _best) { iter >= 2 },
        )
      },
      'GWO' => lambda {
        MHL::GreyWolfSolver.new(
          population_size: 10, dimensions: 2, iterations: 2,
          constraints: real_constraints,
          exit_condition: ->(iter, _best) { iter >= 2 },
        )
      },
      'NSGA-II' => lambda {
        MHL::NSGA2Solver.new(
          population_size: 10, num_objectives: 2, constraints: real_constraints,
          exit_condition: ->(gen, _front) { gen >= 2 },
        )
      },
      'MOEA/D' => lambda {
        MHL::MOEADSolver.new(
          population_size: 10, neighborhood_size: 5, num_objectives: 2,
          constraints: real_constraints,
          exit_condition: ->(gen, _front) { gen >= 2 },
        )
      },
      'random search' => lambda {
        MHL::RandomSearchSolver.new(
          population_size: 10, num_objectives: 2, constraints: real_constraints,
          exit_condition: ->(iter, _archive) { iter >= 2 },
        )
      },
    }
  end

  ['GA', 'PSO', 'QPSO', 'GWO', 'NSGA-II', 'MOEA/D', 'random search'].each do |name|
    it "#{name}: should raise the exception raised by the objective function" do
      expect do
        solvers[name].call.solve(failing_func, concurrent: true)
      end.to raise_exception(ArgumentError, message: be == 'objective function failed')
    end
  end
end
