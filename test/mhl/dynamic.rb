describe MHL::IntegerVectorGenotypeSpace do
  let :constraints do
    Array.new(4) { { from: 0, to: 2 } }
  end

  it 'should generate random genotypes including the upper bound' do
    space = MHL::IntegerVectorGenotypeSpace.new({ dimensions: 4, recombination_type: :uniform,
                                                   constraints: constraints }, nil)
    values = Array.new(300) { space.get_random }.flatten.uniq.sort
    expect(values).to be == [0, 1, 2]
  end

  it 'should leave genes untouched with a zero mutation rate' do
    space = MHL::IntegerVectorGenotypeSpace.new({ dimensions: 4, recombination_type: :uniform,
                                                   mutation_type: :reset, mutation_rate: 0.0,
                                                   constraints: constraints }, nil)
    p1 = { genotype: [1, 1, 1, 1] }
    c1, c2 = space.reproduce_from(p1, p1, nil, nil)
    expect(c1[:genotype]).to be == [1, 1, 1, 1]
    expect(c2[:genotype]).to be == [1, 1, 1, 1]
  end

  it 'should reset every gene to a different valid value with a unitary mutation rate' do
    space = MHL::IntegerVectorGenotypeSpace.new({ dimensions: 4, recombination_type: :uniform,
                                                   mutation_type: :reset, mutation_rate: 1.0,
                                                   constraints: constraints }, nil)
    p1 = { genotype: [1, 1, 1, 1] }
    c1, = space.reproduce_from(p1, p1, nil, nil)
    c1[:genotype].each {|g| expect([0, 2]).to be(:include?, g) }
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
    expect(best[:fitness]).to be == 0
    expect(best[:genotype]).to be == target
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
    expect(best[:height]).to be == 0.0
    expect(alphas.first).to be_within(0.001).of(1.0)
    expect(alphas.last).to be_within(0.001).of(0.5)
  end
end

describe MHL::Dynamic do
  let :problem do
    MHL::Dynamic::IntegerProblem.new(lower: Array.new(12, 0), upper: Array.new(12, 2))
  end

  it 'should map integer vectors to real positions and back' do
    v = [0, 1, 2] * 4
    expect(problem.from_position(problem.to_position(v))).to be == v
    expect(problem.from_position(problem.pso_constraints[:max])).to be == Array.new(12, 2)
  end

  it 'should recall the solutions of the most similar environments' do
    memory = MHL::Dynamic::SolutionMemory.new(capacity: 2)
    memory.store([0], fitness: 1, environment: [10.0, 1.0])
    memory.store([1], fitness: 1, environment: [1.0, 10.0])
    expect(memory.recall([9.0, 2.0], 1)).to be == [[0]]
    memory.store([2], fitness: 1, environment: [1.0, 11.0]) # replaces [1]
    expect(memory.size).to be == 2
    expect(memory.recall([1.0, 10.0], 1)).to be == [[2]]
  end

  it 'should detect changes of the objective function' do
    detector = MHL::Dynamic::ChangeDetector.new(tolerance: 0.01)
    expect(detector.detect(->(_x) { -10.0 }, [[[0], -10.0]]).changed?).to be == false
    expect(detector.detect(->(_x) { -12.0 }, [[[0], -10.0]]).changed?).to be == true
  end

  it 'should add the weighted reconfiguration cost to the objective' do
    objective = MHL::Dynamic::ReconfigurationAwareObjective.new(
      base: ->(_x) { -100.0 },
      reconfiguration: ->(prev, x) { { migrations: prev.zip(x).count {|a,b| a != b } } },
      weights: { migrations: 2.0 },
    )
    expect(objective.call([1, 1, 1])).to be == -100.0
    objective.previous = [1, 1, 1]
    expect(objective.call([1, 0, 0])).to be == -104.0
    expect(objective.breakdown([1, 0, 0])).to be == { migrations: 2 }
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
        expect(results.map(&:fitness).last).to be >= -2
        unless strategy == :restart
          expect(results[2].changed).to be == false
          expect(results[2].iterations).to be == 5
        end
      end
    end
  end

  it 'should decrease alpha linearly and then keep it constant' do
    schedule = MHL::Dynamic::AlphaSchedule.new(alpha_start: 1.0, alpha_end: 0.5, iterations: 5)
    expect(schedule.call(1)).to be_within(0.001).of(1.0)
    expect(schedule.call(3)).to be_within(0.001).of(0.8)
    expect(schedule.call(6)).to be_within(0.001).of(0.5)
    expect(schedule.call(100)).to be_within(0.001).of(0.5)
    expect { MHL::Dynamic::AlphaSchedule.new(alpha_start: 2.0) }.to raise_exception(ArgumentError)
    expect { MHL::Dynamic::AlphaSchedule.new(iterations: 0) }.to raise_exception(ArgumentError)
  end

  it 'should decrease the mutation rate and then hand over to the follow-up controller' do
    solver = Struct.new(:mutation_rate, :mutation_probability).new(0.5, 0.5)
    handed_over = 0
    controller = MHL::Dynamic::HypermutationController.new(
      rate_start: 0.5, rate_end: 0.1, generations: 4,
      probability_start: 0.2, probability_end: 0.6,
      then_controller: ->(_solver, _best) { handed_over += 1 })
    expect(controller.initial_rate).to be == 0.5
    rates = Array.new(4) { controller.call(solver, nil); solver.mutation_rate }
    expect(rates[0]).to be_within(0.001).of(0.4)
    expect(rates[3]).to be_within(0.001).of(0.1)
    expect(solver.mutation_probability).to be_within(0.001).of(0.6)
    expect(handed_over).to be == 0
    2.times { controller.call(solver, nil) }
    expect(handed_over).to be == 2
    expect(solver.mutation_rate).to be_within(0.001).of(0.1)
  end
end
