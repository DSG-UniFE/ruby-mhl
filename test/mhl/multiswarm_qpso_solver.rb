require 'sequential_check'

describe MHL::MultiSwarmQPSOSolver do
  let :logger do
    :stderr
  end

  let :log_level do
    ENV['DEBUG'] ? :debug : :warn
  end

  let :max_iterations do
    5000
  end

  let :solver do
    MHL::MultiSwarmQPSOSolver.new(
      num_swarms: 4,
      swarm_size: 10,
      constraints: {
        min: [-100, -100, -100, -100, -100],
        max: [100,  100,  100,  100,  100]
      },
      exit_condition: lambda { |iteration, best|
        iteration >= max_iterations || best[:height].abs < 0.001
      },
      logger: logger,
      log_level: log_level
    )
  end

  # 5-dimensional negative sphere function: maximum is 0 at origin
  let :func do
    ->(position) { -(position.inject(0.0) { |s, x| s += x**2 }) }
  end

  with 'sequential' do
    # this test checks sequential evaluation, while accuracy is checked by the
    # convergence test below: stop at 0.01 (typically within 100 iterations),
    # like the other PSO tests, to keep its running time low
    let :sequential_solver do
      MHL::MultiSwarmQPSOSolver.new(
        num_swarms: 4,
        swarm_size: 10,
        constraints: {
          min: [-100, -100, -100, -100, -100],
          max: [100,  100,  100,  100,  100]
        },
        exit_condition: lambda { |iteration, best|
          iteration >= 1000 || best[:height].abs < 0.01
        },
        logger: logger,
        log_level: log_level
      )
    end

    it 'should solve a non-thread safe function sequentially' do
      # wrap the function to optimize so that it raises an error if called
      # concurrently
      sequential_func = SequentialCheck.wrap(func)

      result = sequential_solver.solve(sequential_func)
      expect(result).to be_truthy
      expect(result[:height]).to be_truthy
      expect(result[:height]).to be >= -0.01
    end

    it 'should converge to the optimum of a negative sphere function' do
      result = solver.solve(func)

      expect(result).to be_truthy
      expect(result[:height]).to be >= -0.001
      result[:position].each_with_index do |x_i, i|
        expect(x_i).to be_within(1.0).of(0.0)
      end
    end
  end
end
