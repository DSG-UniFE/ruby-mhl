# All the single-objective solvers return (and pass to the exit condition) a
# hash with the best position (position:) and its fitness (fitness:). The GA
# also has genotype: (the same as position:), and the PSO solvers height: (the
# same as fitness:), as in previous versions.
describe 'the result of the single-objective solvers' do
  let :constraints do
    { min: [-5.0, -5.0], max: [5.0, 5.0] }
  end

  let :sphere do
    ->(x) { -x.sum { |v| v**2 } }
  end

  let :solvers do
    {
      'GA' => ->(exit) {
        MHL::GeneticAlgorithmSolver.new(
          population_size: 10, genotype_space_type: :real, recombination_probability: 0.5,
          genotype_space_conf: { dimensions: 2, recombination_type: :intermediate,
                                 constraints: Array.new(2) { { from: -5.0, to: 5.0 } } },
          exit_condition: exit, seed: 1
        )
      },
      'PSO' => ->(exit) {
        MHL::ParticleSwarmOptimizationSolver.new(swarm_size: 10, constraints: constraints,
                                                 exit_condition: exit, seed: 1)
      },
      'QPSO' => ->(exit) {
        MHL::QuantumPSOSolver.new(swarm_size: 10, constraints: constraints,
                                  exit_condition: exit, seed: 1)
      },
      'multi-swarm QPSO' => ->(exit) {
        MHL::MultiSwarmQPSOSolver.new(num_swarms: 2, swarm_size: 6, constraints: constraints,
                                      exit_condition: exit, seed: 1)
      },
      'GWO' => ->(exit) {
        MHL::GreyWolfSolver.new(population_size: 10, constraints: constraints,
                                exit_condition: exit, seed: 1)
      },
    }
  end

  ['GA', 'PSO', 'QPSO', 'multi-swarm QPSO', 'GWO'].each do |name|
    it "#{name} returns the best position and its fitness" do
      seen = []
      exit = ->(iter, best) { seen << best; iter >= 3 }
      result = solvers[name].call(exit).solve(sphere)

      expect(result[:position].size).to be == 2
      expect(result[:fitness]).to be == sphere.call(result[:position])
      seen.each do |best|
        expect(best).to have_keys(:position, :fitness)
      end
      expect(seen.last).to be == result
    end
  end

  it 'GA keeps genotype:' do
    result = solvers['GA'].call(->(iter, _) { iter >= 3 }).solve(sphere)
    expect(result[:genotype]).to be == result[:position]
  end

  ['PSO', 'QPSO', 'multi-swarm QPSO'].each do |name|
    it "#{name} keeps height:" do
      result = solvers[name].call(->(iter, _) { iter >= 3 }).solve(sphere)
      expect(result[:height]).to be == result[:fitness]
    end
  end

  it 'GA works without a logger and without quiet:' do
    result = solvers['GA'].call(->(iter, _) { iter >= 2 }).solve(sphere)
    expect(result[:fitness]).to be_a(Float)
  end
end
