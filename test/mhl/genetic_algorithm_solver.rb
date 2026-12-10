describe MHL::GeneticAlgorithmSolver do

  let :logger do
    :stderr
  end

  let :log_level do
    ENV['DEBUG'] ? :debug : :warn
  end

  it 'should accept bitstring representation genotypes' do
    MHL::GeneticAlgorithmSolver.new(
      population_size: 128,
      genotype_space_type: :bitstring,
      mutation_threshold: 0.5,
      recombination_threshold: 0.5,
      genotype_space_conf: {
        bitstring_length: 120,
      },
      logger: logger,
      log_level: log_level,
    )
  end

  it 'should accept integer representation genotypes' do
    MHL::GeneticAlgorithmSolver.new(
      population_size: 128,
      genotype_space_type: :integer,
      mutation_probability: 0.5,
      recombination_probability: 0.5,
      genotype_space_conf: {
        dimensions: 6,
        recombination_type: :intermediate,
      },
      logger: logger,
      log_level: log_level,
    )
  end

  let :solver do
    MHL::GeneticAlgorithmSolver.new(
      population_size: 40,
      genotype_space_type: :integer,
      mutation_probability: 0.5,
      recombination_probability: 0.5,
      genotype_space_conf: {
        dimensions: 2,
        recombination_type: :intermediate,
        random_func: lambda { Array.new(2) { rand(20) } }
      },
      exit_condition: lambda {|generation,best_sample| best_sample[:fitness] == 0 or generation >= 1000 },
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
      expect(result[:fitness]).to be == 0
    end

  end

  with 'sequential' do

    it 'should solve a non-thread safe function sequentially' do
      # here we create a specially modified version of the function to optimize
      # that raises an error if called concurrently
      mx = Mutex.new
      func = -> position do
        raise "Sequential call check failed" if mx.locked?
        mx.synchronize do
          sleep 0.0005
          -(position.inject(0.0) {|s,x| s += x**2 })
        end
      end

      result = solver.solve(func)
      expect(result[:fitness]).to be == 0
    end

  end

  with 'options' do

    let :integer_opts do
      {
        population_size: 10,
        genotype_space_type: :integer,
        mutation_probability: 0.5,
        recombination_probability: 0.5,
        genotype_space_conf: {
          dimensions: 4,
          recombination_type: :uniform,
          constraints: Array.new(4) { { from: 0, to: 3 } },
        },
        logger: logger,
        log_level: log_level,
      }
    end

    it 'should refuse odd or excessive elitism' do
      expect { MHL::GeneticAlgorithmSolver.new(integer_opts.merge(elitism: 3)) }.to raise_exception(ArgumentError)
      expect { MHL::GeneticAlgorithmSolver.new(integer_opts.merge(elitism: 10)) }.to raise_exception(ArgumentError)
      expect { MHL::GeneticAlgorithmSolver.new(integer_opts.merge(elitism: -2)) }.to raise_exception(ArgumentError)
    end

    it 'should expose the per-gene mutation rate of integer genotypes' do
      solver = MHL::GeneticAlgorithmSolver.new(integer_opts)
      expect(solver.mutation_rate).to be == 1.0
      solver.mutation_rate = 0.25
      expect(solver.mutation_rate).to be == 0.25
    end

    it 'should not support a per-gene mutation rate for bitstring genotypes' do
      solver = MHL::GeneticAlgorithmSolver.new(
        population_size: 10,
        genotype_space_type: :bitstring,
        mutation_threshold: 0.5,
        recombination_threshold: 0.5,
        genotype_space_conf: { bitstring_length: 16 },
        logger: logger,
        log_level: log_level,
      )
      expect(solver.mutation_rate).to be_nil
      expect { solver.mutation_rate = 0.1 }.to raise_exception(ArgumentError)
    end

  end

end
