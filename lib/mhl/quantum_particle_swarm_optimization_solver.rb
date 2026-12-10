require 'concurrent'
require 'logger'
require 'mhl/logging'
require 'mhl/termination'
require 'securerandom'

require 'mhl/qpso_swarm'
require 'mhl/evaluation'
require 'mhl/genetic_operators_utils'

module MHL
  # This solver implements the QPSO Type 2 algorithm.
  #
  # For more information, refer to equation 4.82 of:
  # [SUN11] Jun Sun, Choi-Hong Lai, Xiao-Jun Wu, "Particle Swarm Optimisation:
  # Classical and Quantum Perspectives", CRC Press, 2011
  class QuantumPSOSolver
    include Logging
    include Termination

    DEFAULT_SWARM_SIZE = 40

    # evaluations: number of evaluations of the target function in the last run
    # fitness_history: the best fitness found after each iteration in the last run
    attr_reader :fitness_history, :evaluations

    # deprecated name of fitness_history
    def best_positions
      warn 'best_positions is deprecated: use fitness_history', category: :deprecated, uplevel: 1
      @fitness_history
    end

    def initialize(opts = {})
      @swarm_size = (opts[:swarm_size] || DEFAULT_SWARM_SIZE).to_i

      # seed: (an integer) or random: (a Random instance) makes the search
      # reproducible: every random choice of the solver comes from this
      # generator. Without them, a new generator is used (not Ruby's global one,
      # so that a target function calling srand does not affect the search).
      @random = GeneticOperatorsUtils.random_from_options(opts) || Random.new

      @constraints = opts[:constraints]

      @random_position_func = opts[:random_position_func]

      @start_positions = opts[:start_positions]

      @evaluations = 0

      # contraction-expansion coefficient: either a number or a callable
      # object receiving the iteration number (to implement time-varying
      # schedules, e.g., a high value to favor exploration after a change of
      # the environment that decreases over time to favor exploitation)
      @alpha = opts[:alpha]

      setup_exit_condition(opts)

      setup_logger(opts)

      @fitness_history = []
    end

    # This is the method that solves the optimization problem
    #
    # Parameter func is supposed to be a method (or a Proc, a lambda, or any callable
    # object) that accepts the genotype as argument (that is, the set of
    # parameters) and returns the phenotype (that is, the function result)
    def solve(func, params = {})
      @fitness_history = []
      # initialize particle positions
      init_pos = if @start_positions
                   # start positions have the highest priority. they can be
                   # partial (e.g., a few solutions found in a previous run):
                   # fill the swarm up with random positions
                   @start_positions.first(@swarm_size).map(&:dup) +
                     Array.new([@swarm_size - @start_positions.size, 0].max) { random_position }
                 elsif @random_position_func
                   # random_position_func has the second highest priority
                   Array.new(@swarm_size) { @random_position_func.call }
                 elsif @constraints
                   # constraints were given, so we use them to initialize particle
                   # positions. to this end, we adopt the SPSO 2006-2011 random position
                   # initialization algorithm [CLERC12].
                   Array.new(@swarm_size) { random_position }
                 else
                   raise ArgumentError, 'Not enough information to initialize particle positions!'
                 end

      swarm = QPSOSwarm.new(size: @swarm_size, initial_positions: init_pos,
                            alpha: @alpha, constraints: @constraints,
                            logger: @logger, random: @random)

      # initialize variables
      iter = 0
      overall_best = nil
      # number of evaluations of the target function in this run
      @evaluations = 0

      # iterate until the exit condition is met (see Termination)
      begin
        iter += 1
        @logger.info "QPSO - Starting iteration #{iter}" if @logger

        # assess height for every particle (sequentially, with threads or
        # with child processes, see Evaluation)
        heights = Evaluation.map(swarm.map(&:position), func,
                                 concurrent: params[:concurrent], processes: params[:processes])
        swarm.zip(heights) { |particle, height| particle.assign_height(height) }
        @evaluations += heights.size

        # get swarm attractor (the highest particle)
        swarm_attractor = swarm.update_attractor

        # print results
        if @logger and !@quiet
          @logger.info "> iter #{iter}, best: #{swarm_attractor[:position]}, #{swarm_attractor[:height]}"
        end

        # calculate overall best (that plays the role of swarm attractor)
        overall_best = if overall_best.nil?
                         swarm_attractor
                       else
                         [overall_best, swarm_attractor].max_by { |x| x[:height] }
                       end

        # update fitness_history
        @fitness_history << overall_best[:height]

        # mutate swarm
        swarm.mutate
      end until @exit_condition.call(iter, overall_best)

      overall_best
    end

    private

    # randomization is independent along each dimension
    def random_position
      if @random_position_func
        @random_position_func.call
      elsif @constraints
        @constraints[:min].zip(@constraints[:max]).map do |min_i, max_i|
          min_i + @random.rand * (max_i - min_i)
        end
      else
        raise ArgumentError, 'Not enough information to initialize particle positions!'
      end
    end
  end
end
