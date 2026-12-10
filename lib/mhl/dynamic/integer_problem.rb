require 'securerandom'

module MHL
  module Dynamic

    # Describes an optimization problem over bounded integer vectors (e.g., the
    # placement of components over a set of candidate nodes) and provides the
    # glue needed to solve it with both integer-genotype GAs and real-valued
    # (Q)PSO swarms.
    #
    # Real-valued positions are mapped to integer vectors by flooring each
    # coordinate, so that every integer value v in [lower, upper] owns the
    # [v, v+1) cell of the real search space.
    class IntegerProblem
      attr_reader :lower, :upper, :dimensions

      def initialize(lower:, upper:)
        raise ArgumentError, 'lower and upper must have the same size' unless lower.size == upper.size
        raise ArgumentError, 'lower must not exceed upper' if lower.zip(upper).any? {|l,u| l > u }

        @lower = lower.map(&:to_i).freeze
        @upper = upper.map(&:to_i).freeze
        @dimensions = @lower.size
      end

      # constraints in the format required by IntegerVectorGenotypeSpace
      def ga_constraints
        @lower.zip(@upper).map {|l,u| { from: l, to: u } }
      end

      # constraints in the format required by the (Q)PSO solvers
      def pso_constraints
        # 1e-9 keeps the upper bound within the cell of the largest value
        { min: @lower.map(&:to_f), max: @upper.map {|u| u + 1.0 - 1e-9 } }
      end

      def random_vector(random: Random)
        @lower.zip(@upper).map {|l,u| random.rand(l..u) }
      end

      def clamp(vector)
        vector.each_with_index.map {|v,i| v.to_i.clamp(@lower[i], @upper[i]) }
      end

      # integer vector -> real position (center of the cell)
      def to_position(vector)
        clamp(vector).map {|v| v + 0.5 }
      end

      # real position -> integer vector
      def from_position(position)
        position.each_with_index.map {|x,i| x.floor.clamp(@lower[i], @upper[i]) }
      end

      # returns a copy of vector in which each gene is reset, with probability
      # rate, to a different value drawn uniformly within its bounds
      def perturb(vector, rate, random: Random)
        vector.each_with_index.map do |v,i|
          next v unless random.rand < rate
          next v if @upper[i] == @lower[i]

          w = random.rand(@lower[i]...@upper[i])
          w >= v ? w + 1 : w
        end
      end

      # fraction of genes in which two vectors differ
      def distance(a, b)
        a.zip(b).count {|x,y| x != y } / @dimensions.to_f
      end
    end

  end
end
