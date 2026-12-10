require 'concurrent'
require 'logger'
require 'mhl/logging'
require 'mhl/termination'

require 'mhl/pso_swarm'
require 'mhl/evaluation'
require 'mhl/genetic_operators_utils'

module MHL
  # This solver implements the "canonical" variant of PSO called Constrained
  # PSO. For more information, refer to equation 4.30 of [SUN11].
  class ParticleSwarmOptimizationSolver
    include Logging
    include Termination

    # This is the default swarm size recommended by SPSO 2011 [CLERC12].
    DEFAULT_SWARM_SIZE = 40

    # number of evaluations of the target function in the last run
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
      @evaluations = 0

      @random_position_func = opts[:random_position_func]
      @random_velocity_func = opts[:random_velocity_func]

      @start_positions  = opts[:start_positions]
      @start_velocities = opts[:start_velocities]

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
                   # start positions have the highest priority
                   @start_positions
                 elsif @random_position_func
                   # random_position_func has the second highest priority
                   Array.new(@swarm_size) { @random_position_func.call }
                 elsif @constraints
                   # constraints were given, so we use them to initialize particle
                   # positions. to this end, we adopt the SPSO 2006-2011 random position
                   # initialization algorithm [CLERC12].
                   Array.new(@swarm_size) do
                     min = @constraints[:min]
                     max = @constraints[:max]
                     # randomization is independent along each dimension
                     min.zip(max).map do |min_i, max_i|
                       min_i + @random.rand * (max_i - min_i)
                     end
                   end
                 else
                   raise ArgumentError, 'Not enough information to initialize particle positions!'
                 end

      # initialize particle velocities
      init_vel = if @start_velocities
                   # start velocities have the highest priority
                   @start_velocities
                 elsif @random_velocity_func
                   # random_velocity_func has the second highest priority
                   Array.new(@swarm_size) { @random_velocity_func.call }
                 elsif @constraints
                   # constraints were given, so we use them to initialize particle
                   # velocities. to this end, we adopt the SPSO 2011 random velocity
                   # initialization algorithm [CLERC12].
                   init_pos.map do |p|
                     min = @constraints[:min]
                     max = @constraints[:max]
                     # randomization is independent along each dimension
                     p.zip(min, max).map do |p_i, min_i, max_i|
                       min_vel = min_i - p_i
                       max_vel = max_i - p_i
                       min_vel + @random.rand * (max_vel - min_vel)
                     end
                   end
                 else
                   raise ArgumentError, 'Not enough information to initialize particle velocities!'
                 end

      # setup particles
      swarm = PSOSwarm.new(size: @swarm_size, initial_positions: init_pos,
                           initial_velocities: init_vel,
                           constraints: @constraints, logger: @logger, random: @random)

      # initialize variables
      iter = 0
      overall_best = nil
      # number of evaluations of the target function in this run
      @evaluations = 0

      # iterate until the exit condition is met (see Termination)
      begin
        iter += 1
        @logger.info("PSO - Starting iteration #{iter}") if @logger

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
        @fitness_history << overall_best[:fitness]

        # mutate swarm
        swarm.mutate
      end until @exit_condition.call(iter, overall_best)

      overall_best
    end
  end
end
