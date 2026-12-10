require 'sequential_check'

describe MHL::ParticleSwarmOptimizationSolver do

  let :logger do
    :stderr
  end

  let :log_level do
    ENV['DEBUG'] ? :debug : :warn
  end

  let :solver do
     MHL::ParticleSwarmOptimizationSolver.new(
      constraints: {
        min: [ -100, -100, -100, -100, -100 ],
        max: [  100,  100,  100,  100,  100 ],
      },
      exit_condition: lambda {|iteration,best| best[:height].abs < 0.01 or iteration >= 1000 },
      logger: logger,
      log_level: log_level,
    )
  end

  with 'concurrent' do

    it 'should solve a thread-safe function concurrently' do
      func = -> position do
        -(position.inject(0.0) {|s,x| s += x**2 })
      end

      result = solver.solve(func, concurrent: true)
      expect(result[:height].abs).to be < 0.01
    end

  end

  with 'sequential' do

    it 'should solve a non-thread safe function sequentially' do
      # wrap the function to optimize so that it raises an error if called
      # concurrently
      func = SequentialCheck.wrap(->(position) { -(position.inject(0.0) {|s,x| s += x**2 }) })

      result = solver.solve(func)
      expect(result[:height].abs).to be < 0.01
    end

  end

end
