require 'stringio'

# A minimal solver, with the mutation probability the controllers adapt.
FakeSolver = Struct.new(:mutation_probability)

describe MHL::RechenbergController do
  # best results with improving (or constant) fitness
  def improving(n) = Array.new(n) { |i| { fitness: i.to_f } }
  def constant(n) = Array.new(n) { { fitness: 1.0 } }

  it 'should reject a threshold out of (0, 1)' do
    expect { MHL::RechenbergController.new(5, 0.0) }.to raise_exception(ArgumentError)
    expect { MHL::RechenbergController.new(5, 1.0) }.to raise_exception(ArgumentError)
  end

  it 'should not change the mutation probability for the first generations' do
    solver = FakeSolver.new(0.5)
    controller = MHL::RechenbergController.new(5)
    improving(5).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be == 0.5
  end

  it 'should multiply the mutation probability by TAU when the success ratio is above the threshold' do
    solver = FakeSolver.new(0.5)
    controller = MHL::RechenbergController.new(5)
    improving(6).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be_within(1e-12).of(0.5 * MHL::RechenbergController::TAU)
  end

  it 'should divide the mutation probability by TAU when the success ratio is below the threshold' do
    solver = FakeSolver.new(0.5)
    controller = MHL::RechenbergController.new(5)
    constant(6).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be_within(1e-12).of(0.5 / MHL::RechenbergController::TAU)
  end

  it 'should adapt again after the given number of generations' do
    solver = FakeSolver.new(0.5)
    controller = MHL::RechenbergController.new(3)
    constant(4).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be_within(1e-12).of(0.5 / 1.1)
    constant(2).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be_within(1e-12).of(0.5 / 1.1)
    controller.call(solver, { fitness: 1.0 })
    expect(solver.mutation_probability).to be_within(1e-12).of(0.5 / 1.1 / 1.1)
  end

  it 'should keep the mutation probability within P_M_MIN and P_M_MAX' do
    solver = FakeSolver.new(0.98)
    controller = MHL::RechenbergController.new(1)
    improving(10).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be == MHL::RechenbergController::P_M_MAX

    solver = FakeSolver.new(0.011)
    controller = MHL::RechenbergController.new(1)
    constant(10).each { |best| controller.call(solver, best) }
    expect(solver.mutation_probability).to be == MHL::RechenbergController::P_M_MIN
  end

  it 'should log its changes' do
    output = StringIO.new
    controller = MHL::RechenbergController.new(1, 0.2, Logger.new(output))
    improving(2).each { |best| controller.call(FakeSolver.new(0.5), best) }
    expect(output.string).to be =~ /increasing mutation_probability from 0.5/
  end

  it 'should fail clearly with a solver without mutation probability' do
    expect { MHL::RechenbergController.new.call(FakeSolver.new(nil), { fitness: 1.0 }) }.to \
      raise_exception(ArgumentError, message: be =~ /only with integer genotypes/)
  end

  with 'a GA' do
    def make_ga(type, controller)
      conf = { dimensions: 2, recombination_type: :intermediate }
      if type == :integer
        conf[:constraints] = Array.new(2) { { from: -20, to: 20 } }
      else
        conf[:constraints] = Array.new(2) { { from: -20.0, to: 20.0 } }
      end
      MHL::GeneticAlgorithmSolver.new(
        population_size: 20, genotype_space_type: type, mutation_probability: 0.5,
        recombination_probability: 0.5, genotype_space_conf: conf,
        controller: controller, max_iterations: 30, seed: 1
      )
    end

    it 'should adapt the mutation probability of an integer GA' do
      solver = make_ga(:integer, MHL::RechenbergController.new)
      result = solver.solve(->(x) { -x.sum { |v| v**2 } })
      expect(solver.mutation_probability).not.to be == 0.5
      expect(result[:fitness]).to be > -10
    end

    it 'should fail clearly with a real GA' do
      solver = make_ga(:real, MHL::RechenbergController.new)
      expect { solver.solve(->(x) { -x.sum { |v| v**2 } }) }.to \
        raise_exception(ArgumentError, message: be =~ /only with integer genotypes/)
    end
  end
end

describe MHL::HyperMutationPlusRechenbergController do
  it 'should not adapt the mutation probability for the first keep_for generations' do
    solver = FakeSolver.new(0.5)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 10)
    10.times { |i| controller.call(solver, { fitness: i.to_f }) }
    expect(solver.mutation_probability).to be == 0.5
  end

  it 'should then adapt it with a Rechenberg controller' do
    solver = FakeSolver.new(0.5)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 2)
    # Rechenberg starts at the third generation, and adapts after 6 of them
    8.times { |i| controller.call(solver, { fitness: i.to_f }) }
    expect(solver.mutation_probability).to be_within(1e-12).of(0.5 * MHL::RechenbergController::TAU)
  end

  it 'should apply a reset of the mutation probability at the next generation' do
    solver = FakeSolver.new(0.5)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 2)
    controller.call(solver, { fitness: 0.0 })
    controller.reset_mutation_probability(0.9)
    expect(solver.mutation_probability).to be == 0.5
    controller.call(solver, { fitness: 0.0 })
    expect(solver.mutation_probability).to be == 0.9

    # and keeps it for keep_for generations after the reset
    5.times { controller.call(solver, { fitness: 0.0 }) }
    expect(solver.mutation_probability).to be == 0.9
  end
end

describe MHL::GeneticAlgorithmSolver do
  it 'should reject a mutation probability for non-integer genotypes' do
    solver = MHL::GeneticAlgorithmSolver.new(
      population_size: 4, genotype_space_type: :bitstring,
      mutation_threshold: 0.5, recombination_threshold: 0.5,
      genotype_space_conf: { bitstring_length: 8 }
    )
    expect { solver.mutation_probability = 0.5 }.to \
      raise_exception(ArgumentError, message: be =~ /only for integer genotypes/)
  end
end
