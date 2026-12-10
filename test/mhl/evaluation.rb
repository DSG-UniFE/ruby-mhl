require 'tempfile'

# NOTE: sus does not support skip in before hooks, so every test using child
# processes checks whether fork is available

describe MHL::Evaluation do
  let :points do
    (1..12).map { |i| [i.to_f, -i.to_f] }
  end

  let :func do
    ->(x) { x[0] * 10 + x[1] }
  end

  it 'should return the same values, in order, sequentially, with threads and with processes' do
    skip 'fork not available' unless MHL::ParallelEvaluation.available?

    expected = points.map { |x| func.call(x) }
    expect(MHL::Evaluation.map(points, func)).to be == expected
    expect(MHL::Evaluation.map(points, func, concurrent: true)).to be == expected
    expect(MHL::Evaluation.map(points, func, processes: 3)).to be == expected
  end

  it 'should give processes priority over concurrent' do
    skip 'fork not available' unless MHL::ParallelEvaluation.available?

    pids = MHL::Evaluation.map(points, ->(_x) { Process.pid }, concurrent: true, processes: 2)
    expect(pids).not.to be(:include?, Process.pid)
  end

  it 'should evaluate in this process with processes: 1' do
    pids = MHL::Evaluation.map(points, ->(_x) { Process.pid }, processes: 1)
    expect(pids.uniq).to be == [Process.pid]
  end
end

describe MHL::ParallelEvaluation do
  it 'should return the values of the block, in order, computed in child processes' do
    skip 'fork not available' unless MHL::ParallelEvaluation.available?

    results = MHL::ParallelEvaluation.map((0...10).to_a, 3) { |i| [i * i, Process.pid] }
    expect(results.map(&:first)).to be == (0...10).map { |i| i * i }
    expect(results.map(&:last)).not.to be(:include?, Process.pid)
  end

  it 'should raise in the parent the exception raised by the block' do
    skip 'fork not available' unless MHL::ParallelEvaluation.available?

    expect do
      MHL::ParallelEvaluation.map((0...4).to_a, 2) { |i| i == 2 ? raise(ArgumentError, 'boom') : i }
    end.to raise_exception(MHL::ParallelEvaluation::ChildError,
                           message: be =~ /member 2 raised ArgumentError: boom/)
  end
end

# Every single-objective solver must accept processes: N, evaluating the target
# function in child processes (and never in the parent), and count the
# evaluations in the parent.
describe 'single-objective solvers with evaluation in child processes' do
  let :parent_pid do
    Process.pid
  end

  # negative sphere function, which raises if evaluated in the parent process
  let :func do
    pid = parent_pid
    lambda do |x|
      raise 'evaluated in the parent process' if Process.pid == pid

      -x.sum { |v| v**2 }
    end
  end

  let :constraints do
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
          exit_condition: ->(gen, _best) { gen >= 3 },
          quiet: true,
        )
      },
      'PSO' => lambda {
        MHL::ParticleSwarmOptimizationSolver.new(
          swarm_size: 10, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 3 },
        )
      },
      'QPSO' => lambda {
        MHL::QuantumPSOSolver.new(
          swarm_size: 10, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 3 },
        )
      },
      'multi-swarm QPSO' => lambda {
        MHL::MultiSwarmQPSOSolver.new(
          num_swarms: 2, swarm_size: 5, constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 3 },
        )
      },
      'GWO' => lambda {
        MHL::GreyWolfSolver.new(
          population_size: 10, dimensions: 2, iterations: 3,
          constraints: constraints,
          exit_condition: ->(iter, _best) { iter >= 3 },
        )
      },
    }
  end

  # evaluations expected with the exit conditions above (the multi-swarm QPSO
  # adds and reinitializes swarms, so its count is not fixed)
  let :expected_evaluations do
    { 'GA' => 30, 'PSO' => 30, 'QPSO' => 30, 'GWO' => 40 }
  end

  ['GA', 'PSO', 'QPSO', 'multi-swarm QPSO', 'GWO'].each do |name|
    it "#{name}: should evaluate the target function in child processes" do
      skip 'fork not available' unless MHL::ParallelEvaluation.available?

      solver = solvers[name].call
      result = solver.solve(func, processes: 2, concurrent: true)
      expect(result).to be_a(Hash)
      expect(solver.evaluations).to be > 0
      if expected_evaluations[name]
        expect(solver.evaluations).to be == expected_evaluations[name]
      end
    end
  end
end

describe MHL::Dynamic::DynamicSolver do
  let :problem do
    MHL::Dynamic::IntegerProblem.new(lower: Array.new(6, 0), upper: Array.new(6, 2))
  end

  let :target do
    [0, 1, 2, 2, 1, 0]
  end

  [:ga, :qpso].each do |algorithm|
    it "should evaluate in child processes and count all the evaluations (#{algorithm})" do
      skip 'fork not available' unless MHL::ParallelEvaluation.available?

      Tempfile.create('mhl-pids') do |log|
        # record the process of each evaluation (in a file, as the memory of
        # the child processes is lost)
        func = lambda do |x|
          File.open(log.path, 'a') { |f| f.puts(Process.pid) }
          -x.zip(target).sum { |a, b| (a - b).abs }
        end

        make_solver = lambda do
          MHL::Dynamic::DynamicSolver.new(problem: problem, algorithm: algorithm, strategy: :warm_start,
                                          population_size: 10, iterations: 5, random: Random.new(1))
        end

        sequential = make_solver.call
        2.times { sequential.optimize(func) }
        File.write(log.path, '')

        parallel = make_solver.call
        results = Array.new(2) { parallel.optimize(func, processes: 2) }
        pids = File.readlines(log.path).map(&:to_i)

        expect(results.map(&:evaluations)).to be == sequential.history.map(&:evaluations)
        expect(pids.size).to be == results.sum(&:evaluations)
        # only change detection (one evaluation of the previous best) runs in
        # this process
        expect(pids.count(Process.pid)).to be == 1
      end
    end
  end
end
