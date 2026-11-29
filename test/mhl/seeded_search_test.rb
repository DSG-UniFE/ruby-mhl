require 'test_helper'

# Reproducibility of the multi-objective solvers with opts[:seed], and the
# random search baseline.
describe 'multi-objective solvers with a seed' do
  let :dimensions do
    10
  end

  let :constraints do
    { min: Array.new(dimensions, 0.0), max: Array.new(dimensions, 1.0) }
  end

  # ZDT1 [DEB02]: the Pareto-optimal front is f2 = 1 - sqrt(f1)
  let :zdt1 do
    lambda do |variables|
      n = variables.size
      f1 = variables[0]
      g = 1.0 + 9.0 * variables[1...n].inject(0.0, :+) / (n - 1)
      f2 = g * (1.0 - Math.sqrt(f1 / g))
      [f1, f2]
    end
  end

  let :solvers do
    {
      nsga2: lambda do |seed|
        MHL::NSGA2Solver.new(population_size: 20, num_objectives: 2, constraints: constraints,
                             seed: seed, exit_condition: ->(gen, _front) { gen >= 10 })
      end,
      moead: lambda do |seed|
        MHL::MOEADSolver.new(population_size: 20, neighborhood_size: 5, num_objectives: 2,
                             constraints: constraints, seed: seed,
                             exit_condition: ->(gen, _front) { gen >= 10 })
      end,
      random_search: lambda do |seed|
        MHL::RandomSearchSolver.new(population_size: 20, num_objectives: 2, constraints: constraints,
                                    seed: seed, exit_condition: ->(it, _archive) { it >= 10 })
      end
    }
  end

  %i[nsga2 moead random_search].each do |name|
    it "#{name}: the same seed gives the same Pareto front" do
      a = solvers[name].call(42).solve(zdt1)
      b = solvers[name].call(42).solve(zdt1)
      assert_equal a, b
    end

    it "#{name}: the same seed gives the same Pareto front with concurrent evaluation" do
      a = solvers[name].call(42).solve(zdt1)
      b = solvers[name].call(42).solve(zdt1, concurrent: true)
      assert_equal a, b
    end

    it "#{name}: different seeds give different Pareto fronts" do
      a = solvers[name].call(1).solve(zdt1)
      b = solvers[name].call(2).solve(zdt1)
      refute_equal a, b
    end

    it "#{name}: the same seed gives the same Pareto front with evaluation in 4 processes" do
      skip 'fork not available' unless MHL::ParallelEvaluation.available?
      a = solvers[name].call(42).solve(zdt1)
      b = solvers[name].call(42).solve(zdt1, processes: 4)
      assert_equal a, b
    end

    it "#{name}: a Random instance can be passed instead of a seed" do
      a = solvers[name].call(7).solve(zdt1)
      solver = solvers[name].call(nil)
      solver.instance_variable_set(:@random, Random.new(7))
      assert_equal a, solver.solve(zdt1)
    end
  end
end

describe MHL::ParallelEvaluation do
  before do
    skip 'fork not available' unless MHL::ParallelEvaluation.available?
  end

  it 'should evaluate every member without objectives, in order' do
    pop = (0...10).map { |i| { variables: [i.to_f] } }
    pop[3][:objectives] = [:kept]
    MHL::ParallelEvaluation.call(pop, ->(x) { [x[0] * 2, Process.pid] }, 3)
    assert_equal [:kept], pop[3][:objectives]
    (pop - [pop[3]]).each { |m| assert_equal m[:variables][0] * 2, m[:objectives][0] }
    refute_includes pop.map { |m| m[:objectives][1] }, Process.pid
  end

  it 'should raise in the parent an exception of the objective function' do
    pop = (0...4).map { |i| { variables: [i] } }
    err = assert_raises(MHL::ParallelEvaluation::ChildError) do
      MHL::ParallelEvaluation.call(pop, ->(x) { x[0] == 2 ? raise(ArgumentError, 'boom') : [x[0]] }, 2)
    end
    assert_match(/member 2 raised ArgumentError: boom/, err.message)
  end

  it 'should return results larger than a pipe buffer' do
    pop = (0...3).map { |i| { variables: [i] } }
    MHL::ParallelEvaluation.call(pop, ->(x) { Array.new(100_000, x[0]) }, 3)
    pop.each { |m| assert_equal 100_000, m[:objectives].size }
  end
end

describe MHL::RandomSearchSolver do
  let :constraints do
    { min: [0.0, 0.0, 0.0], max: [1.0, 1.0, 1.0] }
  end

  it 'should require constraints' do
    assert_raises(ArgumentError) { MHL::RandomSearchSolver.new(num_objectives: 2) }
  end

  it 'should require at least 2 objectives' do
    assert_raises(ArgumentError) do
      MHL::RandomSearchSolver.new(num_objectives: 1, constraints: constraints)
    end
  end

  it 'should evaluate population_size points per iteration and return a non-dominated set' do
    evaluations = 0
    func = lambda do |x|
      evaluations += 1
      [x[0], 1.0 - x[0] + x[1] + x[2]]
    end
    solver = MHL::RandomSearchSolver.new(population_size: 15, num_objectives: 2,
                                         constraints: constraints, seed: 3,
                                         exit_condition: ->(it, _archive) { it >= 4 })
    result = solver.solve(func)

    assert_equal 60, evaluations
    assert_equal 4, solver.best_positions.size
    refute_empty result
    result.each do |a|
      a[:variables].each { |v| assert_includes 0.0..1.0, v }
      result.each do |b|
        refute MHL::DominanceUtils.dominates?(a[:objectives], b[:objectives])
      end
    end
  end

  it 'should use random_position_func when given' do
    solver = MHL::RandomSearchSolver.new(population_size: 4, num_objectives: 2,
                                         constraints: constraints,
                                         random_position_func: -> { [0.5, 0.5, 0.5] },
                                         exit_condition: ->(it, _archive) { it >= 1 })
    result = solver.solve(->(x) { [x[0], x[1]] })
    result.each { |s| assert_equal [0.5, 0.5, 0.5], s[:variables] }
  end
end
