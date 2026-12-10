require 'securerandom'

module MHL

  # This class implements a genotype with real space representation
  #
  # Mutation is power mutation [DEEP07]: a gene moves towards one of its
  # bounds by a fraction s = u ** k of the distance from it, with u uniform in
  # [0, 1). mutation_strength: is the mean of s, 1 / (k + 1) (default 1/11,
  # i.e., k = 10), so the higher the strength, the larger the mutations.
  class RealVectorGenotypeSpace
    DEFAULT_MUTATION_STRENGTH = 1.0 / 11.0

    attr_reader :mutation_strength

    def initialize(opts, logger)
      @random_func = opts[:random_func]

      # generator of the random numbers (a Random instance; by default, a new
      # generator, so that a target function calling srand does not affect it)
      @random = opts[:random] || Random.new

      @dimensions = opts[:dimensions].to_i
      unless @dimensions and @dimensions > 0
        raise ArgumentError, 'The number of dimensions must be a positive integer!'
      end

      # TODO: enable to choose which recombination function to use
      case opts[:recombination_type].to_s
      when /intermediate/i
        @recombination_func = :extended_intermediate_recombination
      when /line/i
        @recombination_func = :extended_line_recombination
      else
        raise ArgumentError, 'Recombination function must be either line or intermediate!'
      end

      @constraints = opts[:constraints]
      if !@constraints or @constraints.size != @dimensions
        raise ArgumentError, 'Real-valued GA variants require constraints!'
      end

      self.mutation_strength = opts[:mutation_strength] || DEFAULT_MUTATION_STRENGTH

      @logger = logger
    end

    # mean fraction of the distance from the bound that a mutation covers, in
    # (0, 1)
    def mutation_strength=(strength)
      unless strength.is_a?(Numeric) and strength > 0.0 and strength < 1.0
        raise ArgumentError, 'Mutation strength must be in (0, 1)!'
      end
      @mutation_strength = strength.to_f
      # exponent of power mutation
      @mutation_exponent = 1.0 / @mutation_strength - 1.0
    end

    def get_random
      if @random_func
        @random_func.call
      else
        if @constraints
          # NOTE: @random.rand(n) would return integers when the
          # constraints are integers, and a value in [0,1) when n is 0
          @constraints.map{|x| x[:from] + @random.rand * (x[:to] - x[:from]) }
        else
          raise 'Automated random genotype generation when no constraints are provided is not implemented yet!'
        end
      end
    end

    # reproduction with power mutation and line or intermediate recombination
    def reproduce_from(p1, p2, mutation_rv, recombination_rv)
      # make copies of p1 and p2
      # (we're only interested in the :genotype key)
      c1 = { genotype: p1[:genotype].dup }
      c2 = { genotype: p2[:genotype].dup }

      # mutation comes first
      power_mutation(c1[:genotype], mutation_rv)
      power_mutation(c2[:genotype], mutation_rv)

      # and then recombination
      send(@recombination_func, c1[:genotype], c2[:genotype], recombination_rv)

      if @constraints
        repair_chromosome(c1[:genotype])
        repair_chromosome(c2[:genotype])
      end

      return c1, c2
    end


    private

      # power mutation [DEEP07]
      # NOTE: this mutation operator won't work unless constraints are given
      def power_mutation(parent, mutation_rv)
        s = mutation_rv.next ** @mutation_exponent

        min = @constraints.map{|x| x[:from] }
        max = @constraints.map{|x| x[:to] }

        parent.each_index do |i|
          # NOTE: convert to float to avoid integer division with integer
          # constraints, and leave degenerate (from == to) dimensions alone
          range = (max[i] - min[i]).to_f
          next unless range > 0.0

          t_i = (parent[i] - min[i]) / range

          if @random.rand >= t_i
            # sometimes the variation will be positive ...
            parent[i] += s * (max[i] - parent[i])
          else
            # ... and sometimes it will be negative
            parent[i] -= s * (parent[i] - min[i])
          end
        end
      end

      # extended intermediate recombination [MUHLENBEIN93] (see [LUKE15] page 42)
      def extended_intermediate_recombination(g1, g2, recombination_rv)
        # TODO: disable this check in non-debugging mode
        raise ArgumentError, 'g1 and g2 must have the same dimension' unless g1.size == g2.size

        # recombination
        g1.each_index do |i|
          begin
            alpha = recombination_rv.next
            beta  = recombination_rv.next
            t = alpha * g1[i] + (1.0 - alpha) * g2[i]
            s =  beta * g2[i] + (1.0 -  beta) * g1[i]
          end
          g1[i] = t
          g2[i] = s
        end
      end

      # extended line recombination [MUHLENBEIN93] (see [LUKE15] page 42)
      def extended_line_recombination(g1, g2, recombination_rv)
        # TODO: disable this check in non-debugging mode
        raise ArgumentError, 'g1 and g2 must have the same dimension' unless g1.size == g2.size

        alpha = recombination_rv.next
        beta  = recombination_rv.next

        # recombination
        g1.each_index do |i|
          t = alpha * g1[i] + (1.0 - alpha) * g2[i]
          s =  beta * g2[i] + (1.0 -  beta) * g1[i]
          g1[i] = t
          g2[i] = s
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
