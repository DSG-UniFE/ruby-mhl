require 'concurrent'
require 'erv'
require 'logger'
require 'mhl/logging'
require 'mhl/termination'

require 'mhl/bitstring_genotype_space'
require 'mhl/integer_vector_genotype_space'
require 'mhl/real_vector_genotype_space'
require 'mhl/evaluation'
require 'mhl/genetic_operators_utils'


module MHL

  class GeneticAlgorithmSolver
    include Logging
    include Termination

    # mutation_probability is the parameter that controls the intensity of mutation
    # fitness_history: the best fitness found after each iteration in the last run
    attr_reader :mutation_probability, :fitness_history, :evaluations

    # deprecated name of fitness_history
    def best_positions
      warn 'best_positions is deprecated: use fitness_history', category: :deprecated, uplevel: 1
      @fitness_history
    end

    def initialize(opts)
      @population_size = opts[:population_size].to_i
      unless @population_size and @population_size.even?
        raise ArgumentError, 'Even population size required!'
      end

      setup_exit_condition(opts)
      @start_population = opts[:genotype_space_conf][:start_population]

      # number of best individuals copied unchanged into the next generation
      # (default 0, i.e., no elitism, which was the original behavior)
      @elitism = opts[:elitism].to_i
      unless @elitism >= 0 and @elitism < @population_size and @elitism.even?
        raise ArgumentError, 'Elitism must be a non-negative even number lower than the population size!'
      end

      @controller = opts[:controller]

      # seed: (an integer) or random: (a Random instance) makes the search
      # reproducible: every random choice of the solver (including those of
      # the genotype space and of the mutation and recombination random
      # variables) comes from this generator. Without them, a new generator is
      # used (not Ruby's global one, so that a target function calling srand
      # does not affect the search).
      @random = GeneticOperatorsUtils.random_from_options(opts) || Random.new
      genotype_space_conf = opts[:genotype_space_conf].merge(random: @random)

      setup_logger(opts)

      @fitness_history = []

      # perform genotype space-specific configuration
      case opts[:genotype_space_type]
      when :integer
        @genotype_space = IntegerVectorGenotypeSpace.new(genotype_space_conf, @logger)

        begin
          @mutation_probability = opts[:mutation_probability].to_f
          @mutation_rv = \
            ERV::RandomVariable.new(distribution: :geometric,
                                    args: { rng: @random, probability_of_success: @mutation_probability })
        rescue
          raise ArgumentError, 'Mutation probability configuration is wrong.'
        end

        begin
          p_r = opts[:recombination_probability].to_f
          @recombination_rv = \
            ERV::RandomVariable.new(distribution: :uniform,
                                    args: { rng: @random, min_value: -p_r, max_value: 1.0 + p_r })
        rescue
          raise ArgumentError, 'Recombination probability configuration is wrong.'
        end

      when :real
        @genotype_space = RealVectorGenotypeSpace.new(genotype_space_conf, @logger)

        # we have no mutation probability related parameters
        @mutation_rv = ERV::RandomVariable.new(distribution: :uniform, args: { rng: @random, max_value: 1.0 })

        begin
          p_r = opts[:recombination_probability].to_f
          @recombination_rv = \
            ERV::RandomVariable.new(distribution: :uniform,
                                    args: { rng: @random, min_value: -p_r, max_value: 1.0 + p_r })
        rescue
          raise ArgumentError, 'Recombination probability configuration is wrong.'
        end

      when :bitstring
        @genotype_space   = BitstringGenotypeSpace.new(genotype_space_conf)
        @recombination_rv = ERV::RandomVariable.new(distribution: :uniform, args: { rng: @random, max_value: 1.0 })
        @mutation_rv      = ERV::RandomVariable.new(distribution: :uniform, args: { rng: @random, max_value: 1.0 })
      else
        raise ArgumentError, 'Only integer and bitstring genotype representations are supported!'
      end

      @evaluations = 0

    end

    # probability that each gene is mutated (only for integer genotypes; see
    # IntegerVectorGenotypeSpace)
    def mutation_rate
      @genotype_space.respond_to?(:mutation_rate) ? @genotype_space.mutation_rate : nil
    end

    def mutation_rate=(rate)
      unless @genotype_space.respond_to?(:mutation_rate=)
        raise ArgumentError, 'Mutation rate is supported only for integer genotypes'
      end
      @genotype_space.mutation_rate = rate
    end

    # Strength of mutation, a positive number that grows with the size of the
    # mutations, for any genotype (it is what RechenbergController adapts):
    # * integer genotypes (with mutation_type :delta): the mean mutation delta,
    #   1 / mutation_probability;
    # * real genotypes: the mean fraction of the distance from the bound
    #   covered by power mutation (see RealVectorGenotypeSpace);
    # * bitstring genotypes: the probability of flipping each bit
    #   (mutation_threshold).
    def mutation_strength
      case @genotype_space
      when IntegerVectorGenotypeSpace
        check_delta_mutation
        1.0 / @mutation_probability
      when RealVectorGenotypeSpace
        @genotype_space.mutation_strength
      when BitstringGenotypeSpace
        @genotype_space.mutation_threshold
      end
    end

    def mutation_strength=(strength)
      case @genotype_space
      when IntegerVectorGenotypeSpace
        check_delta_mutation
        unless strength.is_a?(Numeric) and strength > 1.0
          raise ArgumentError, 'Mutation strength must be greater than 1 for integer genotypes!'
        end
        self.mutation_probability = 1.0 / strength
      when RealVectorGenotypeSpace
        @genotype_space.mutation_strength = strength
      when BitstringGenotypeSpace
        @genotype_space.mutation_threshold = strength
      end
    end

    # range of the mutation strength that controllers should keep to:
    # * integer genotypes: mean deltas between 1/0.99 and 100 (i.e., mutation
    #   probabilities between 0.01 and 0.99);
    # * real genotypes: between 0.001 and 0.5 (power mutation exponents
    #   between 999 and 1);
    # * bitstring genotypes: flip probabilities between 0.001 and 0.5.
    def mutation_strength_range
      case @genotype_space
      when IntegerVectorGenotypeSpace
        check_delta_mutation
        (1.0 / 0.99)..100.0
      else
        0.001..0.5
      end
    end

    # mutation probability (only for integer genotypes): the parameter of the
    # geometric distribution of the mutations, whose mean is
    # 1 / mutation_probability (so, the higher the probability, the smaller
    # the mutations)
    def mutation_probability=(new_mp)
      unless @genotype_space.is_a?(IntegerVectorGenotypeSpace)
        raise ArgumentError, 'Mutation probability is supported only for integer genotypes'
      end
      unless new_mp > 0.0 and new_mp < 1.0
        raise ArgumentError, 'Mutation probability needs to be > 0 and < 1'
      end
      @mutation_probability = new_mp
      @mutation_rv = \
        ERV::RandomVariable.new(distribution: :geometric,
                                args: { rng: @random, :probability_of_success => @mutation_probability })
    end

    # This is the method that solves the optimization problem
    #
    # Parameter func is supposed to be a method (or a Proc, a lambda, or any callable
    # object) that accepts the genotype as argument (that is, the set of
    # parameters) and returns the phenotype (that is, the function result)
    def solve(func, params={})
      @fitness_history = []
      # setup population
      if @start_population.nil?
        population = Array.new(@population_size) do
          # generate random genotype according to the chromosome type
          { genotype: @genotype_space.get_random }
        end
      else
        # the start population can be partial (e.g., a few solutions found
        # in a previous run): fill it up with random individuals
        population = @start_population.first(@population_size).map do |x|
          { genotype: x.dup }
        end
        while population.size < @population_size
          population << { genotype: @genotype_space.get_random }
        end
      end

      # initialize variables
      gen = 0
      overall_best = nil
      # number of evaluations of the target function in this run
      @evaluations = 0

      # iterate until the exit condition is met (see Termination)
      begin
        gen += 1
        @logger.info("GA - Starting generation #{gen}") if @logger

        # assess fitness for every member of the population (sequentially,
        # with threads or with child processes, see Evaluation)
        fitness = Evaluation.map(population.map { |member| member[:genotype] }, func,
                                 concurrent: params[:concurrent], processes: params[:processes])
        population.zip(fitness) { |member, value| member[:fitness] = value }
        @evaluations += population.size

        # find fittest member
        population_best = population.max_by {|x| x[:fitness] }

        # calculate overall best
        if overall_best.nil?
          overall_best = population_best
        else
          overall_best = [ overall_best, population_best ].max_by {|x| x[:fitness] }
        end
        # position: is the same as genotype:, for a result format common to
        # all the single-objective solvers
        overall_best[:position] = overall_best[:genotype]

        # update fitness_history
        @fitness_history << overall_best[:fitness]

        # print overall_best
        @logger&.info "> gen #{gen}, overall_best: #{overall_best[:genotype]}, #{overall_best[:fitness]}" unless @quiet

        # execute controller
        @controller.call(self, overall_best) if @controller

        # selection by binary tournament
        children = new_generation(population)

        # update population and generation number
        population = children
      end until @exit_condition.call(gen, overall_best)

      # return best sample
      overall_best
    end


    private

      # reproduction with point mutation and one-point crossover
      def new_generation(population)
        population_size = population.size

        # check correct population size
        # TODO: disable this check in non-debugging mode
        raise ArgumentError, 'Population size error!' if population_size != @population_size

        # prepare children, starting from the elite (if any)
        children = population.max_by(@elitism) {|x| x[:fitness] }.map do |x|
          { genotype: x[:genotype].dup }
        end

        # select members to reproduce through binary tournament
        selected = Array.new(@population_size - @elitism) { |i| binary_tournament(population) }
        selected.shuffle!(random: @random)

        # reproduction
        selected.each_slice(2) do |p1, p2|
          # get two new samples...
          c1, c2 = @genotype_space.reproduce_from(p1, p2, @mutation_rv, @recombination_rv)

          # ...and add them to the children population
          children.push(c1, c2)

          # check correct population size
          # TODO: disable this check in non-debugging mode
          raise 'Children size error!' if children.size > population_size
        end

        return children
      end

      # the mutation strength of integer genotypes is that of delta mutation
      # (random resetting does not depend on mutation_probability)
      def check_delta_mutation
        return if @genotype_space.mutation_type == :delta

        raise ArgumentError, 'Mutation strength is supported only with :delta mutation for integer genotypes'
      end

      # This method implements binary tournament selection, which is probably
      # the most popular selection method for genetic algorithms
      def binary_tournament(population)
        i = @random.rand(population.size)
        j = @random.rand(population.size - 1)
        j += 1 if j >= i

        select_fittest(population[i], population[j])
      end

      def select_fittest(*a)
        # TODO: disable this check in non-debugging mode
        raise 'Attempting to select the fittest sample of an empty population!' if a.empty?
        a.max_by {|x| x[:fitness] }
      end
  end

end
