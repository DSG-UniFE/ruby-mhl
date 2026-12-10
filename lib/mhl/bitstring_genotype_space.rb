require 'mhl/bitstring'

module MHL

  # This class implements a genotype with bitstring representation
  class BitstringGenotypeSpace
    # probability of flipping each bit in a mutation
    attr_reader :mutation_threshold

    def initialize(opts)
      @bitstring_length = opts[:bitstring_length].to_i
      self.mutation_threshold = opts[:mutation_threshold] || 0.5
      @recombination_threshold = opts[:recombination_threshold] || 0.5
      unless @bitstring_length and @bitstring_length > 0
        raise ArgumentError, 'Must have positive integer bitstring_length'
      end

      # generator of the random numbers (a Random instance; by default, a new
      # generator, so that a target function calling srand does not affect it)
      @random = opts[:random] || Random.new

      @random_func = opts[:random_func] || default_random_func(opts[:random_one_to_zero_ratio] || 1.0)
    end

    def mutation_threshold=(threshold)
      unless threshold.is_a?(Numeric) and threshold >= 0.0 and threshold <= 1.0
        raise ArgumentError, 'Mutation threshold must be in [0, 1]!'
      end
      @mutation_threshold = threshold.to_f
    end

    def get_random
      @random_func.call
    end

    # reproduction with bitflip mutation and one-point crossover
    def reproduce_from(p1, p2, mutation_rv, recombination_rv)
      # make copies of p1 and p2
      # (we're only interested in the :genotype key)
      c1 = { :genotype => p1[:genotype].dup }
      c2 = { :genotype => p2[:genotype].dup }

      # mutation comes first
      bitflip_mutation(c1[:genotype], mutation_rv)
      bitflip_mutation(c2[:genotype], mutation_rv)

      # and then recombination
      c1[:genotype], c2[:genotype] =
        onepoint_crossover(c1[:genotype], c2[:genotype], recombination_rv)

      return c1, c2
    end

    private

      def bitflip_mutation(bitstring, mutation_rv)
        # TODO: disable this check in non-debugging mode
        unless bitstring.length == @bitstring_length
          raise 'Error! Different bit string sizes!'
        end

        @bitstring_length.times do |i|
          if mutation_rv.next < @mutation_threshold
            bitstring[i] = (bitstring[i] == 1 ? 0 : 1)
          end
        end
      end

      def onepoint_crossover(bitstring1, bitstring2, recombination_rv)
        # TODO: disable this check in non-debugging mode
        unless bitstring1.length == @bitstring_length and bitstring2.length == @bitstring_length
          raise 'Error! Different bit string sizes!'
        end

        # crossover needs at least 2 bits
        if recombination_rv.next < @recombination_threshold and bitstring1.length >= 2
          size     = bitstring1.length
          # crossover point in 1..size-1 (the bits below it come from one
          # parent, the others from the other one)
          point    = 1 + @random.rand(size - 1)
          # (only to_i, length and new(integer, length) are used, so that
          # bit strings of the bitstring gem, e.g. from a custom random_func,
          # work as well)
          low_bits  = (1 << point) - 1                 # lowest point bits
          high_bits = ((1 << size) - 1) ^ low_bits     # highest size-point bits
          b1, b2    = bitstring1.to_i, bitstring2.to_i
          new_b1    = bitstring1.class.new((b1 & low_bits) | (b2 & high_bits), size)
          new_b2    = bitstring2.class.new((b2 & low_bits) | (b1 & high_bits), size)
          return new_b1, new_b2
        end
        return bitstring1, bitstring2
      end

      def default_random_func(one_to_zero_ratio)
        random_percentage_of_ones = one_to_zero_ratio / (1.0 + one_to_zero_ratio)
        lambda do
          str = Array.new(@bitstring_length) do
            @random.rand < random_percentage_of_ones ? '1' : '0'
          end.join
          BitString.new(str, @bitstring_length)
        end
      end

  end

end
