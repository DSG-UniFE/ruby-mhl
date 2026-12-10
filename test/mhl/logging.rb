require 'stringio'

describe MHL::Logging do
  let :klass do
    Class.new do
      include MHL::Logging
      attr_reader :logger, :quiet

      def initialize(opts)
        setup_logger(opts)
      end
    end
  end

  it 'should not log without a logger' do
    object = klass.new({})
    expect(object.logger).to be_nil
    expect(object.quiet).to be_nil
  end

  it 'should create a logger for :stdout and :stderr' do
    expect(klass.new(logger: :stdout).logger).to be_a(Logger)
    expect(klass.new(logger: :stderr).logger).to be_a(Logger)
  end

  it 'should use the given logger and set its level' do
    logger = Logger.new(StringIO.new)
    object = klass.new(logger: logger, log_level: :warn, quiet: true)
    expect(object.logger).to be_equal(logger)
    expect(logger.level).to be == Logger::WARN
    expect(object.quiet).to be == true
  end

  it 'should be used by every solver' do
    [MHL::GeneticAlgorithmSolver, MHL::ParticleSwarmOptimizationSolver,
     MHL::QuantumPSOSolver, MHL::MultiSwarmQPSOSolver, MHL::GreyWolfSolver,
     MHL::NSGA2Solver, MHL::MOEADSolver, MHL::RandomSearchSolver].each do |solver|
      expect(solver.include?(MHL::Logging)).to be == true
    end
  end
end
