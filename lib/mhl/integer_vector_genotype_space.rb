require 'securerandom'

module MHL

  # This class implements a genotype with integer space representation
  #
  # Options (in addition to dimensions, random_func and constraints):
  #
  # * recombination_type: :intermediate, :line or :uniform. Uniform crossover
  #   swaps each gene between the parents with probability 0.5; it is the
  #   natural choice for categorical genes (e.g., the index of the node
  #   hosting a component), for which interpolating between parents makes no
  #   sense.
  # * mutation_type: :delta (default) perturbs genes by a geometrically
  #   distributed delta [TORTONESI16]; :reset replaces genes with a value drawn
  #   uniformly within the constraints (random resetting, requires
  #   constraints), again the natural choice for categorical genes.
  # * mutation_rate: probability that each gene is mutated (default 1.0, i.e.,
  #   all genes, which was the only available behavior before this option was
  #   introduced). It can be changed at run time (see #mutation_rate=), e.g.,
  #   to implement hypermutation in dynamic environments.
  class IntegerVectorGenotypeSpace
    attr_reader :mutation_rate, :mutation_type

    def initialize(opts, logger)
      @random_func = opts[:random_func]

      # generator of the random numbers (a Random instance; by default, a new
      # generator, so that a target function calling srand does not affect it)
      @random = opts[:random] || Random.new

      @dimensions = opts[:dimensions].to_i
      unless @dimensions and @dimensions > 0
        raise ArgumentError, 'Must have positive integer dimensions'
      end

      case opts[:recombination_type].to_s
      when /intermediate/i
        @recombination_func = :extended_intermediate_recombination_int
      when /line/i
        @recombination_func = :extended_line_recombination_int
      when /uniform/i
        @recombination_func = :uniform_recombination_int
      else
        raise ArgumentError, 'Recombination function must be either line, intermediate, or uniform!'
      end

      @constraints = opts[:constraints]
      if @constraints and @constraints.size != @dimensions
        raise ArgumentError, 'Constraints must be provided for every dimension!'
      end

      @mutation_type = (opts[:mutation_type] || :delta).to_sym
      unless %i[delta reset].include?(@mutation_type)
        raise ArgumentError, 'Mutation type must be either :delta or :reset!'
      end
      if @mutation_type == :reset and @constraints.nil?
        raise ArgumentError, 'Random resetting mutation requires constraints!'
      end

      self.mutation_rate = opts[:mutation_rate].nil? ? 1.0 : opts[:mutation_rate]

      @logger = logger
    end

    def mutation_rate=(rate)
      rate = rate.to_f
      unless rate >= 0.0 and rate <= 1.0
        raise ArgumentError, 'Mutation rate must be in the [0,1] range!'
      end
      @mutation_rate = rate
    end

    def get_random
      if @random_func
        @random_func.call
      else
        if @constraints
          # NOTE: constraints are inclusive at both ends (see repair_chromosome)
          @constraints.map{|x| x[:from] + @random.rand(x[:to] - x[:from] + 1) }
        else
          raise 'Automated random genotype generation when no constraints are provided is not implemented yet!'
        end
      end
    end

    # reproduction with mutation (geometric delta or random resetting)
    # followed by recombination
    def reproduce_from(p1, p2, mutation_rv, recombination_rv)
      # make copies of p1 and p2
      # (we're only interested in the :genotype key)
      c1 = { genotype: p1[:genotype].dup }
      c2 = { genotype: p2[:genotype].dup }

      # mutation comes first
      mutate(c1[:genotype], mutation_rv)
      mutate(c2[:genotype], mutation_rv)

      # and then recombination
      send(@recombination_func, c1[:genotype], c2[:genotype], recombination_rv)

      if @constraints
        repair_chromosome(c1[:genotype])
        repair_chromosome(c2[:genotype])
      end

      return c1, c2
    end


    private

      def mutate(g, mutation_rv)
        case @mutation_type
        when :delta
          random_delta_mutation(g, mutation_rv)
        when :reset
          random_reset_mutation(g)
        end
      end

      def mutate_gene?
        @mutation_rate >= 1.0 or @random.rand < @mutation_rate
      end

      # mutation based on random perturbations of the individual's
      # chromosomes, according to a geometric distribution [TORTONESI16]
      def random_delta_mutation(g, mutation_rv)
        g.each_index do |i|
          next unless mutate_gene?

          delta = mutation_rv.next

          if @random.rand >= 0.5
            # half of the times the variation will be positive ...
            g[i] += delta
          else
            # ... and half of the times it will be negative
            g[i] -= delta
          end
        end
      end

      # random resetting: the mutated gene takes a different value drawn
      # uniformly within the constraints
      def random_reset_mutation(g)
        g.each_index do |i|
          next unless mutate_gene?

          from = @constraints[i][:from]
          to   = @constraints[i][:to]
          next if to <= from

          # draw among the to - from values different from the current one
          v = from + @random.rand(to - from)
          v += 1 if v >= g[i]
          g[i] = v
        end
      end

      # integer variant of extended intermediate recombination [MUHLENBEIN93]
      # (see [LUKE15] page 65)
      def extended_intermediate_recombination_int(g1, g2, recombination_rv)
        # TODO: disable this check in non-debugging mode
        raise ArgumentError, 'g1 and g2 must have the same dimension' unless g1.size == g2.size

        # recombination
        g1.each_index do |i|
          begin
            alpha = recombination_rv.next
            beta  = recombination_rv.next
            t = (alpha * g1[i] + (1.0 - alpha) * g2[i] + 0.5).floor
            s = ( beta * g2[i] + (1.0 -  beta) * g1[i] + 0.5).floor
          end
          g1[i] = t
          g2[i] = s
        end
      end

      # integer variant of extended line recombination [MUHLENBEIN93] (see
      # [LUKE15] page 64)
      def extended_line_recombination_int(g1, g2, recombination_rv)
        # TODO: disable this check in non-debugging mode
        raise ArgumentError, 'g1 and g2 must have the same dimension' unless g1.size == g2.size

        alpha = recombination_rv.next
        beta  = recombination_rv.next

        # recombination
        g1.each_index do |i|
          t = (alpha * g1[i] + (1.0 - alpha) * g2[i] + 0.5).floor
          s = ( beta * g2[i] + (1.0 -  beta) * g1[i] + 0.5).floor
          g1[i] = t
          g2[i] = s
        end
      end

      # uniform crossover (see [LUKE15] page 38): every gene is swapped
      # between the two chromosomes with probability 0.5
      def uniform_recombination_int(g1, g2, _recombination_rv)
        raise ArgumentError, 'g1 and g2 must have the same dimension' unless g1.size == g2.size

        g1.each_index do |i|
          g1[i], g2[i] = g2[i], g1[i] if @random.rand < 0.5
        end
      end

      def repair_chromosome(g)
        g.each_index do |i|
          if g[i] < @constraints[i][:from]
            range = "[#{@constraints[i][:from]},#{@constraints[i][:to]}]"
            @logger.debug "repairing g[#{i}] #{g[i]} to fit within #{range}" if @logger
            g[i] = @constraints[i][:from]
            @logger.debug "g[#{i}] repaired as: #{g[i]}" if @logger
          elsif g[i] > @constraints[i][:to]
            range = "[#{@constraints[i][:from]},#{@constraints[i][:to]}]"
            @logger.debug "repairing g[#{i}] #{g[i]} to fit within #{range}" if @logger
            g[i] = @constraints[i][:to]
            @logger.debug "g[#{i}] repaired as: #{g[i]}" if @logger
          end
        end
      end

  end

end
