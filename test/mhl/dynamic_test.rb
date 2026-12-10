require 'test_helper'

describe MHL::IntegerVectorGenotypeSpace do
  let :constraints do
    Array.new(4) { { from: 0, to: 2 } }
  end

  it 'should generate random genotypes including the upper bound' do
    space = MHL::IntegerVectorGenotypeSpace.new({ dimensions: 4, recombination_type: :uniform,
                                                   constraints: constraints }, nil)
    values = Array.new(300) { space.get_random }.flatten.uniq.sort
    _(values).must_equal [0, 1, 2]
  end

  it 'should leave genes untouched with a zero mutation rate' do
    space = MHL::IntegerVectorGenotypeSpace.new({ dimensions: 4, recombination_type: :uniform,
                                                   mutation_type: :reset, mutation_rate: 0.0,
                                                   constraints: constraints }, nil)
    p1 = { genotype: [1, 1, 1, 1] }
    c1, c2 = space.reproduce_from(p1, p1, nil, nil)
    _(c1[:genotype]).must_equal [1, 1, 1, 1]
    _(c2[:genotype]).must_equal [1, 1, 1, 1]
  end

  it 'should reset every gene to a different valid value with a unitary mutation rate' do
    space = MHL::IntegerVectorGenotypeSpace.new({ dimensions: 4, recombination_type: :uniform,
                                                   mutation_type: :reset, mutation_rate: 1.0,
                                                   constraints: constraints }, nil)
    p1 = { genotype: [1, 1, 1, 1] }
    c1, = space.reproduce_from(p1, p1, nil, nil)
    c1[:genotype].each {|g| _([0, 2]).must_include g }
  end
end

describe MHL::GeneticAlgorithmSolver do
  it 'should keep the elite and support partial start populations' do
    target = [2, 0, 1, 2, 0, 1, 2, 0]
    func = ->(x) { -x.zip(target).count {|a,b| a != b } }
    solver = MHL::GeneticAlgorithmSolver.new(
      population_size: 20,
      genotype_space_type: :integer,
      mutation_probability: 0.5,
      recombination_probability: 0.5,
      elitism: 2,
      genotype_space_conf: {
        dimensions: 8,
        recombination_type: :uniform,
        mutation_type: :reset,
        mutation_rate: 0.1,
        constraints: Array.new(8) { { from: 0, to: 2 } },
        start_population: [target],
      },
      exit_condition: ->(gen, _best) { gen >= 3 },
      quiet: true,
    )
    best = solver.solve(func)
    _(best[:fitness]).must_equal 0
    _(best[:genotype]).must_equal target
  end
end

describe MHL::QuantumPSOSolver do
  it 'should accept a time-varying alpha and a partial start swarm' do
    alphas = []
    schedule = MHL::Dynamic::AlphaSchedule.new(alpha_start: 1.0, alpha_end: 0.5, iterations: 4)
    recorder = ->(it) { alphas << schedule.call(it); alphas.last }
    solver = MHL::QuantumPSOSolver.new(
      swarm_size: 10,
      constraints: { min: [-10, -10], max: [10, 10] },
      alpha: recorder,
      start_positions: [[0.0, 0.0]],
      exit_condition: ->(iter, _best) { iter >= 6 },
    )
    best = solver.solve(->(x) { -(x[0] ** 2 + x[1] ** 2) })
    _(best[:height]).must_equal 0.0
    _(alphas.first).must_be_close_to 1.0
    _(alphas.last).must_be_close_to 0.5
  end
end

describe MHL::Dynamic do
  let :problem do
    MHL::Dynamic::IntegerProblem.new(lower: Array.new(12, 0), upper: Array.new(12, 2))
  end

  it 'should map integer vectors to real positions and back' do
    v = [0, 1, 2] * 4
    _(problem.from_position(problem.to_position(v))).must_equal v
    _(problem.from_position(problem.pso_constraints[:max])).must_equal Array.new(12, 2)
  end

  it 'should recall the solutions of the most similar environments' do
    memory = MHL::Dynamic::SolutionMemory.new(capacity: 2)
    memory.store([0], fitness: 1, environment: [10.0, 1.0])
    memory.store([1], fitness: 1, environment: [1.0, 10.0])
    _(memory.recall([9.0, 2.0], 1)).must_equal [[0]]
    memory.store([2], fitness: 1, environment: [1.0, 11.0]) # replaces [1]
    _(memory.size).must_equal 2
    _(memory.recall([1.0, 10.0], 1)).must_equal [[2]]
  end

  it 'should detect changes of the objective function' do
    detector = MHL::Dynamic::ChangeDetector.new(tolerance: 0.01)
    _(detector.detect(->(_x) { -10.0 }, [[[0], -10.0]]).changed?).must_equal false
    _(detector.detect(->(_x) { -12.0 }, [[[0], -10.0]]).changed?).must_equal true
  end

  it 'should add the weighted reconfiguration cost to the objective' do
    objective = MHL::Dynamic::ReconfigurationAwareObjective.new(
      base: ->(_x) { -100.0 },
      reconfiguration: ->(prev, x) { { migrations: prev.zip(x).count {|a,b| a != b } } },
      weights: { migrations: 2.0 },
    )
    _(objective.call([1, 1, 1])).must_equal(-100.0)
    objective.previous = [1, 1, 1]
    _(objective.call([1, 0, 0])).must_equal(-104.0)
    _(objective.breakdown([1, 0, 0])).must_equal({ migrations: 2 })
  end

  [:ga, :qpso].each do |algorithm|
    [:restart, :warm_start, :explore].each do |strategy|
      it "should track a moving optimum (#{algorithm}, #{strategy})" do
        solver = MHL::Dynamic::DynamicSolver.new(problem: problem, algorithm: algorithm,
                                                 strategy: strategy, population_size: 30,
                                                 iterations: 60, no_change_iterations: 5,
                                                 memory: MHL::Dynamic::SolutionMemory.new,
                                                 random: Random.new(42))
        targets = [[0, 1, 2] * 4, [2, 1, 0] * 4, [2, 1, 0] * 4]
        results = targets.each_with_index.map do |target, i|
          func = ->(x) { -x.zip(target).sum {|a,b| (a - b).abs } }
          solver.optimize(func, environment: [i.to_f])
        end
        _(results.map(&:fitness).last).must_be :>=, -2
        unless strategy == :restart
          _(results[2].changed).must_equal false
          _(results[2].iterations).must_equal 5
        end
      end
    end
  end

  it 'should decrease alpha linearly and then keep it constant' do
    schedule = MHL::Dynamic::AlphaSchedule.new(alpha_start: 1.0, alpha_end: 0.5, iterations: 5)
    _(schedule.call(1)).must_be_close_to 1.0
    _(schedule.call(3)).must_be_close_to 0.8
    _(schedule.call(6)).must_be_close_to 0.5
    _(schedule.call(100)).must_be_close_to 0.5
    assert_raises(ArgumentError) { MHL::Dynamic::AlphaSchedule.new(alpha_start: 2.0) }
    assert_raises(ArgumentError) { MHL::Dynamic::AlphaSchedule.new(iterations: 0) }
  end

  it 'should decrease the mutation rate and then hand over to the follow-up controller' do
    solver = Struct.new(:mutation_rate, :mutation_probability).new(0.5, 0.5)
    handed_over = 0
    controller = MHL::Dynamic::HypermutationController.new(
      rate_start: 0.5, rate_end: 0.1, generations: 4,
      probability_start: 0.2, probability_end: 0.6,
      then_controller: ->(_solver, _best) { handed_over += 1 })
    _(controller.initial_rate).must_equal 0.5
    rates = Array.new(4) { controller.call(solver, nil); solver.mutation_rate }
    _(rates[0]).must_be_close_to 0.4
    _(rates[3]).must_be_close_to 0.1
    _(solver.mutation_probability).must_be_close_to 0.6
    _(handed_over).must_equal 0
    2.times { controller.call(solver, nil) }
    _(handed_over).must_equal 2
    _(solver.mutation_rate).must_be_close_to 0.1
  end
end
