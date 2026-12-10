require 'concurrent'
require 'logger'
require 'mhl/logging'
require 'mhl/termination'
require 'securerandom'

require 'mhl/charged_swarm'
require 'mhl/evaluation'
require 'mhl/genetic_operators_utils'

module MHL
  # This solver implements the multiswarm QPSO algorithm, based on a number of
  # charged (QPSO Type 2) and neutral (PSO) swarms.
  # Filippo: this idea comes from the Blackwell et al. 2006 to extend what
  # was initially proposed in Blackwell et al. 2004
  # TODO: change the swarm type to QPSO2 (not using it at the moment)
  #
  # For more information, refer to:
  # [BLACKWELLBRANKE04] Tim Blackwell, Jürgen Branke, "Multi-swarm Optimization
  # in Dynamic Environments", Applications of Evolutionary Computing, pp.
  # 489-500, Springer, 2004. DOI: 10.1007/978-3-540-24653-4_50

  # but also to:

  # Blackwell, Tim, and Jürgen Branke. "Multiswarms, exclusion, and
  # anti-convergence in dynamic environments." IEEE transactions on
  # evolutionary computation 10.4 (2006): 459-472.

  # Blackwell, Branke, and Li, 2008, "Particle Swarms for Dynamic
  # Optimization Problems", which improved the first version of the algorithhm

  class MultiSwarmQPSOSolver
    include Logging
    include Termination

    # evaluations: number of evaluations of the target function in the last run
    # fitness_history: the best fitness found after each iteration in the last run
    attr_reader :fitness_history, :evaluations

    # deprecated name of fitness_history
    def best_positions
      warn 'best_positions is deprecated: use fitness_history', category: :deprecated, uplevel: 1
      @fitness_history
    end

    DEFAULT_SWARM_SIZE = 20
    DEFAULT_NEXCESS = 3

    def initialize(opts = {})
      @swarm_size = (opts[:swarm_size] || DEFAULT_SWARM_SIZE).to_i

      @num_swarms = opts[:num_swarms].to_i
      raise ArgumentError, 'Number of swarms is a required parameter!' unless @num_swarms

      # store the maximum number of swarms as a fixed limit
      @max_swarms = @num_swarms

      # seed: (an integer) or random: (a Random instance) makes the search
      # reproducible: every random choice of the solver comes from this
      # generator. Without them, a new generator is used (not Ruby's global one,
      # so that a target function calling srand does not affect the search).
      @random = GeneticOperatorsUtils.random_from_options(opts) || Random.new

      @constraints = opts[:constraints]

      @random_position_func = opts[:random_position_func]
      @random_velocity_func = opts[:random_velocity_func]

      @start_positions  = opts[:start_positions]
      @start_velocities = opts[:start_velocities]

      setup_exit_condition(opts)

      # http://vigir.missouri.edu/~gdesouza/Research/Conference_CDs/IEEE_WCCI_2020/CEC/Papers/E-24158.pdf
      @r_excl = 1.0

      setup_logger(opts)

      @fitness_history = []

      @evaluations = 0
    end

    # This is the method that solves the optimization problem
    #
    # Parameter func is supposed to be a method (or a Proc, a lambda, or any callable
    # object) that accepts the genotype as argument (that is, the set of
    # parameters) and returns the phenotype (that is, the function result)
    #
    # Like the other solvers, it evaluates the target function in N child
    # processes with processes: N, or in multiple threads with concurrent: true
    # (see Evaluation).
    def solve(func, params = {})
      @fitness_history = []
      @evaluations = 0

      swarms = Array.new(@num_swarms) do |index|
        init_pos = generate_random_positions(index)
        init_vel = generate_random_velocities(init_pos, index)

        ChargedSwarm.new(size: @swarm_size, initial_positions: init_pos,
                         initial_velocities: init_vel,
                         constraints: @constraints, logger: @logger, random: @random)
      end

      if @constraints
        @search_space_extension = []
        min = @constraints[:min]
        max = @constraints[:max]
        min.zip(max).each do |lb, ub|
          @search_space_extension << ub - lb
        end
      end

      # initialize variables
      iter = 0

      # evaluate each particle
      evaluate_particles(swarms, func, params)

      # calculate overall best
      swarm_attractors = swarms.map { |s| s.update_attractor }
      overall_best = swarm_attractors.max_by { |x| x[:height] }

      average_space_extension = @search_space_extension.max
      @dimension = @constraints[:min].length
      @r_excl = average_space_extension / ((2 * swarms.length)**(1.0 / @dimension))
      # iterate until the exit condition is met (see Termination)
      begin
        @logger.debug "r_excl: #{@r_excl} @num_swarms: #{swarms.length}" if @logger
        iter += 1
        @logger.info "MultiSwarm QPSO - Starting iteration #{iter}" if @logger
        @logger.debug "Swarms: #{swarms.length}" if @logger

        # anti-convergence phase
        # this phase is necessary to ensure that a swarm is "spread" enough to
        # effectively follow the movements of a "peak" in the solution space.
        # A swarm is considered converged if its diameter (maximum distance
        # between any pair of particles) is less than 2 * r_excl.
        converged_swarms = []
        worst_swarm = nil

        swarms.each do |swarm|
          swarm_converged = true
          swarm.particles.combination(2).each do |p1, p2|
            d_temp = 0
            p1.position.zip(p2.position).each do |x1, x2|
              d_temp += (x1 - x2)**2
            end
            d = Math.sqrt(d_temp)
            if d > 2 * @r_excl
              swarm_converged = false
              break
            end
          end
          next unless swarm_converged

          converged_swarms << swarm
          if worst_swarm.nil? || (swarm.update_attractor[:height] < worst_swarm.update_attractor[:height])
            worst_swarm = swarm
          end
        end

        not_converged_count = swarms.length - converged_swarms.length

        if converged_swarms.length == swarms.length
          # all swarms have converged — add a new swarm if below the maximum
          @logger&.debug "All swarms converged (#{swarms.length} swarms)"
          if swarms.length < @max_swarms
            @logger&.debug 'Adding a new swarm'
            init_pos = generate_random_positions
            init_vel = generate_random_velocities(init_pos)
            new_swarm = ChargedSwarm.new(size: @swarm_size, initial_positions: init_pos,
                                         initial_velocities: init_vel,
                                         constraints: @constraints, logger: @logger, random: @random)
            evaluate_particles([new_swarm], func, params)
            new_swarm.update_attractor
            swarms << new_swarm
          end
        elsif not_converged_count > DEFAULT_NEXCESS && worst_swarm
          # too many non-converged swarms — remove the worst converged one
          swarms.delete(worst_swarm)
          @logger&.debug "Number of active swarms: #{swarms.length}"
        end

        # update and evaluate the swarms. to detect changes, re-evaluate the
        # attractors of the swarms (before they move) together with the
        # particles, so that all the evaluations of the iteration run in a
        # single (possibly parallel) batch
        attractor_positions = swarms.map { |s| s.swarm_attractor[:position] }
        bestfits = swarms.map(&:bestfit)
        swarms.each(&:mutate)
        bestvals = evaluate_particles(swarms, func, params, attractor_positions)
        bestvals.zip(bestfits) do |bestval, bestfit|
          if bestval != bestfit
            @logger&.info "> iter #{iter}, Detected change! Before best was #{bestfit}, now is #{bestval}"
          end
        end
        # update attractors (the highest particle in each swarm)

        swarm_attractors = swarms.map(&:update_attractor)
        best_attractor = swarm_attractors.max_by { |x| x[:height] }

        # calculate overall best
        overall_best = if overall_best.nil?
                         best_attractor
                       else
                         [overall_best, best_attractor].max_by { |x| x[:height] }
                       end

        # update fitness_history
        @fitness_history << overall_best[:height]

        # print results
        if @logger && !@quiet
          @logger.info "> iter #{iter}, best: #{best_attractor[:position]}, #{best_attractor[:height]}"
        end

        # exclusion phase
        # this phase is necessary to preserve diversity between swarms. we need
        # to ensure that swarm attractors are distant at least r_{excl} units
        # from each other. if the attractors of two swarms are closer than
        # r_{excl}, we randomly reinitialize the worst of those swarms.

        reinit_swarms = []

        swarms.combination(2).each do |s1, s2|
          s1_best = s1.update_attractor
          s2_best = s2.update_attractor

          next unless s1_best && s2_best && !(reinit_swarms.include?(s1) || reinit_swarms.include?(s2))

          dist = 0

          s1_best[:position].zip(s2_best[:position]).each do |x1, x2|
            dist += (x1 - x2)**2
          end
          dist = Math.sqrt(dist)
          if dist < @r_excl
            @logger&.debug "Swarms are colliding #{dist} #{@r_excl}"
            reinit_swarms << if s1_best[:height] <= s2_best[:height]
                               s1
                             else
                               s2
                             end
          else
            @logger&.debug "Swarms are not colliding #{dist} #{@r_excl}"
          end
        end

        new_swarms = reinit_swarms.map do |s|
          init_pos = generate_random_positions
          init_vel = generate_random_velocities(init_pos)
          [s, ChargedSwarm.new(size: @swarm_size, initial_positions: init_pos,
                               initial_velocities: init_vel,
                               constraints: @constraints, logger: @logger, random: @random)]
        end
        evaluate_particles(new_swarms.map(&:last), func, params)
        new_swarms.each do |s, new_swarm|
          new_swarm.update_attractor
          swarms[swarms.index(s)] = new_swarm
        end

        # recalculate exclusion radius based on the current number of active swarms
        @r_excl = average_space_extension / ((2 * swarms.length)**(1.0 / @dimension))
      end until @exit_condition.call(iter, overall_best)

      overall_best
    end

    private

    # Evaluates the target function (sequentially, with threads or with child
    # processes, see Evaluation) on the positions of all the particles of the
    # given swarms, and on the given extra points, in a single batch. Returns
    # the values of the target function on the extra points.
    def evaluate_particles(swarms, func, params, extra_points = [])
      particles = swarms.flat_map(&:to_a)
      values = Evaluation.map(extra_points + particles.map(&:position), func,
                              concurrent: params[:concurrent], processes: params[:processes])
      @evaluations += values.size
      extra_values = values.shift(extra_points.size)
      particles.zip(values) { |particle, height| particle.assign_height(height) }
      extra_values
    end

    # Generate random positions for a new swarm.
    # When index is provided, it's used to slice start_positions for the initial setup.
    def generate_random_positions(index = nil)
      if @start_positions && index
        @start_positions[index * @swarm_size, @swarm_size]
      elsif @random_position_func
        Array.new(@swarm_size) { @random_position_func.call }
      elsif @constraints
        # SPSO 2006-2011 random position initialization [CLERC12]
        Array.new(@swarm_size) do
          min = @constraints[:min]
          max = @constraints[:max]
          min.zip(max).map do |min_i, max_i|
            min_i + @random.rand * (max_i - min_i)
          end
        end
      else
        raise ArgumentError, 'Not enough information to initialize particle positions!'
      end
    end

    # Generate random velocities for a new swarm.
    # When index is provided, it's used to slice start_velocities for the initial setup.
    def generate_random_velocities(positions, index = nil)
      if @start_velocities && index
        @start_velocities[index * @swarm_size, @swarm_size]
      elsif @random_velocity_func
        Array.new(@swarm_size) { @random_velocity_func.call }
      elsif @constraints
        # SPSO 2011 random velocity initialization [CLERC12]
        positions.map do |p|
          min = @constraints[:min]
          max = @constraints[:max]
          p.zip(min, max).map do |p_i, min_i, max_i|
            min_vel = min_i - p_i
            max_vel = max_i - p_i
            min_vel + @random.rand * (max_vel - min_vel)
          end
        end
      else
        raise ArgumentError, 'Not enough information to initialize particle velocities!'
      end
    end
  end
end
