require 'stringio'

module RechenbergFixtures
  TAU = MHL::RechenbergController::TAU

  # A minimal solver, with the mutation strength the controllers adapt.
  class FakeSolver
    attr_accessor :mutation_strength, :mutation_probability

    def initialize(strength, range = 0.001..0.5)
      @mutation_strength = strength
      @range = range
    end

    def mutation_strength_range = @range
  end

  # best results with improving (or constant) fitness
  def improving(n) = Array.new(n) { |i| { fitness: i.to_f } }
  def constant(n) = Array.new(n) { { fitness: 1.0 } }
end

describe MHL::RechenbergController do
  include RechenbergFixtures

  it 'should reject a threshold out of (0, 1)' do
    expect { MHL::RechenbergController.new(5, 0.0) }.to raise_exception(ArgumentError)
    expect { MHL::RechenbergController.new(5, 1.0) }.to raise_exception(ArgumentError)
  end

  it 'should not change the mutation strength for the first generations' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::RechenbergController.new(5)
    improving(5).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be == 0.1
  end

  it 'should increase the mutation strength when the success ratio is above the threshold' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::RechenbergController.new(5)
    improving(6).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 * RechenbergFixtures::TAU)
  end

  it 'should decrease the mutation strength when the success ratio is below the threshold' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::RechenbergController.new(5)
    constant(6).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 / RechenbergFixtures::TAU)
  end

  it 'should keep the mutation strength when the success ratio equals the threshold' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::RechenbergController.new(5)
    # 1 improvement out of 5 generations
    [0.0, 1.0, 1.0, 1.0, 1.0, 1.0].each { |f| controller.call(solver, { fitness: f }) }
    expect(solver.mutation_strength).to be == 0.1

    # (also with a window of 10 generations, where 2/10 is not exactly 0.2)
    controller = MHL::RechenbergController.new(10)
    [0.0, 1.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0].each { |f| controller.call(solver, { fitness: f }) }
    expect(solver.mutation_strength).to be == 0.1
  end

  it 'should change the mutation strength by the given factor' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::RechenbergController.new(5, factor: 1 / 0.817)
    improving(6).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 / 0.817)
    expect(controller.factor).to be_within(1e-12).of(1 / 0.817)

    controller = MHL::RechenbergController.new(5, factor: 1.5)
    constant(6).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 / 0.817 / 1.5)
  end

  it 'should have a default factor of 1.1' do
    expect(MHL::RechenbergController.new.factor).to be == 1.1
    expect(MHL::RechenbergController::TAU).to be == MHL::RechenbergController::DEFAULT_FACTOR
  end

  it 'should reject invalid parameters' do
    expect { MHL::RechenbergController.new(5, 0.2, factor: 1.0) }.to raise_exception(ArgumentError)
    expect { MHL::RechenbergController.new(5, 0.2, factor: 0.8) }.to raise_exception(ArgumentError)
    expect { MHL::RechenbergController.new(0) }.to raise_exception(ArgumentError)
  end

  it 'should adapt again after the given number of generations' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::RechenbergController.new(3)
    constant(4).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 / RechenbergFixtures::TAU)
    constant(2).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 / RechenbergFixtures::TAU)
    controller.call(solver, { fitness: 1.0 })
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 / RechenbergFixtures::TAU / RechenbergFixtures::TAU)
  end

  it 'should keep the mutation strength within the range of the solver' do
    solver = RechenbergFixtures::FakeSolver.new(0.48)
    controller = MHL::RechenbergController.new(1)
    improving(10).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be == 0.5

    solver = RechenbergFixtures::FakeSolver.new(0.0011)
    controller = MHL::RechenbergController.new(1)
    constant(10).each { |best| controller.call(solver, best) }
    expect(solver.mutation_strength).to be == 0.001
  end

  it 'should log its changes' do
    output = StringIO.new
    controller = MHL::RechenbergController.new(1, 0.2, Logger.new(output))
    improving(2).each { |best| controller.call(RechenbergFixtures::FakeSolver.new(0.1), best) }
    expect(output.string).to be =~ /increasing mutation strength from 0.1/
  end
end

describe MHL::HyperMutationPlusRechenbergController do
  include RechenbergFixtures

  it 'should not adapt the mutation strength for the first keep_for generations' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 10)
    10.times { |i| controller.call(solver, { fitness: i.to_f }) }
    expect(solver.mutation_strength).to be == 0.1
  end

  it 'should then adapt it with a Rechenberg controller' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 2)
    # Rechenberg starts at the third generation, and adapts after 6 of them
    8.times { |i| controller.call(solver, { fitness: i.to_f }) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.1 * RechenbergFixtures::TAU)
  end

  it 'should apply a reset of the mutation strength at the next generation' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 2)
    controller.call(solver, { fitness: 0.0 })
    controller.reset_mutation_strength(0.4)
    expect(solver.mutation_strength).to be == 0.1
    controller.call(solver, { fitness: 0.0 })
    expect(solver.mutation_strength).to be == 0.4

    # and keeps it for keep_for generations after the reset
    5.times { controller.call(solver, { fitness: 0.0 }) }
    expect(solver.mutation_strength).to be == 0.4
  end

  it 'should configure its Rechenberg controller' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::HyperMutationPlusRechenbergController.new(keep_for: 1, generations: 2, factor: 2.0)
    # Rechenberg starts at the second generation, and adapts after 3 of them
    4.times { |i| controller.call(solver, { fitness: i.to_f }) }
    expect(solver.mutation_strength).to be_within(1e-12).of(0.2)
  end

  it 'should still apply a reset of the mutation probability' do
    solver = RechenbergFixtures::FakeSolver.new(0.1)
    controller = MHL::HyperMutationPlusRechenbergController.new
    controller.reset_mutation_probability(0.2)
    controller.call(solver, { fitness: 0.0 })
    expect(solver.mutation_probability).to be == 0.2
  end
end

describe 'the mutation strength of the GA' do
  include RechenbergFixtures

  def make_ga(type, controller: nil, **conf)
    space = { dimensions: 2, recombination_type: :intermediate }.merge(conf)
    case type
    when :integer
      space[:constraints] ||= Array.new(2) { { from: -1000, to: 1000 } }
    when :real
      space[:constraints] ||= Array.new(2) { { from: -1000.0, to: 1000.0 } }
    when :bitstring
      # (a flip probability of 0.1, below the top of the range)
      space = { bitstring_length: 32, mutation_threshold: 0.1 }.merge(conf)
    end
    MHL::GeneticAlgorithmSolver.new(
      population_size: 20, genotype_space_type: type, mutation_probability: 0.5,
      recombination_probability: 0.5, genotype_space_conf: space,
      controller: controller, max_iterations: 30, seed: 1
    )
  end

  # mean absolute change per gene (fraction of flipped bits, for bitstrings)
  # caused by mutation alone, by reproducing from two identical parents
  def mutation_size(solver, parent, n = 2000)
    space = solver.instance_variable_get(:@genotype_space)
    mutation = solver.instance_variable_get(:@mutation_rv)
    recombination = solver.instance_variable_get(:@recombination_rv)
    changes = Array.new(n) do
      child, = space.reproduce_from({ genotype: parent.dup }, { genotype: parent.dup },
                                    mutation, recombination)
      if parent.is_a?(MHL::BitString)
        (child[:genotype].to_i ^ parent.to_i).digits(2).count(1) / parent.length.to_f
      else
        child[:genotype].zip(parent).sum { |a, b| (a - b).abs } / parent.size.to_f
      end
    end
    changes.sum / n
  end

  it 'should be the mean delta for integer genotypes' do
    solver = make_ga(:integer)
    expect(solver.mutation_strength).to be == 2.0
    solver.mutation_strength = 4.0
    expect(solver.mutation_probability).to be == 0.25
    expect(solver.mutation_strength_range.min).to be_within(1e-12).of(1 / 0.99)
    expect(solver.mutation_strength_range.max).to be == 100.0
    expect { solver.mutation_strength = 1.0 }.to raise_exception(ArgumentError)
  end

  it 'should be the flip probability for bitstring genotypes' do
    solver = make_ga(:bitstring, mutation_threshold: 0.3)
    expect(solver.mutation_strength).to be == 0.3
    solver.mutation_strength = 0.1
    expect(solver.mutation_strength).to be == 0.1
  end

  it 'should be 1/11 by default for real genotypes' do
    solver = make_ga(:real)
    expect(solver.mutation_strength).to be_within(1e-12).of(1.0 / 11)
    expect(make_ga(:real, mutation_strength: 0.2).mutation_strength).to be == 0.2
    expect { solver.mutation_strength = 1.0 }.to raise_exception(ArgumentError)
  end

  it 'should not be supported by integer genotypes with random resetting' do
    solver = make_ga(:integer, mutation_type: :reset)
    expect { solver.mutation_strength }.to raise_exception(ArgumentError, message: be =~ /:delta/)
  end

  [
    [:integer, [0, 0], [1.5, 3.0, 8.0]],
    [:real, [0.0, 0.0], [0.02, 0.1, 0.3]],
    [:bitstring, MHL::BitString.new(0, 32), [0.05, 0.2, 0.4]],
  ].each do |type, parent, strengths|
    it "should give larger mutations as it grows (#{type})" do
      sizes = strengths.map do |strength|
        solver = make_ga(type)
        solver.mutation_strength = strength
        mutation_size(solver, parent)
      end
      sizes.each_cons(2) { |smaller, larger| expect(larger).to be > smaller * 1.5 }
    end

    it "should be increased by a Rechenberg controller while the search improves (#{type})" do
      solver = make_ga(type)
      initial = solver.mutation_strength
      strengths = []
      controller = MHL::RechenbergController.new(3)
      # always improving
      7.times { |i| controller.call(solver, { fitness: i.to_f }); strengths << solver.mutation_strength }
      expect(strengths.last).to be_within(1e-12).of(initial * RechenbergFixtures::TAU * RechenbergFixtures::TAU)
    end

    it "should work with a Rechenberg controller in a real run (#{type})" do
      rechenberg = MHL::RechenbergController.new
      strengths = []
      # records the mutation strength after every generation
      recorder = lambda do |solver, best|
        rechenberg.call(solver, best)
        strengths << solver.mutation_strength
      end
      solver = make_ga(type, controller: recorder)
      initial = solver.mutation_strength
      func = type == :bitstring ? ->(g) { g.population(1) } : ->(x) { -x.sum { |v| v**2 } }
      solver.solve(func)
      expect(strengths.uniq.size).to be > 1
      expect(strengths.first).to be == initial
      range = solver.mutation_strength_range
      strengths.each do |strength|
        expect(strength).to be >= range.min
        expect(strength).to be <= range.max
      end
    end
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
