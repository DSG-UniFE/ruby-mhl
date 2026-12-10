require 'test_helper'

describe MHL::IntegerVectorGenotypeSpace do

  let :logger do
    l = Logger.new(STDERR)
    l.level = ENV['DEBUG'] ? :debug : :warn
    l
  end

  it 'should refuse to work with non-positive dimensions' do
    assert_raises(ArgumentError) do
      MHL::IntegerVectorGenotypeSpace.new(
        {
          dimensions: -rand(100),
          recombination_type: :intermediate,
          # random_func: lambda { Array.new(2) { rand(20) } }
        },
        logger
      )
    end
  end

  it 'should refuse to work with non- line or intermediate recombination' do
    assert_raises(ArgumentError) do
      MHL::IntegerVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :something,
        },
        logger
      )
    end
  end

  describe 'with constraints' do
    it 'should enforce constraints on generation' do
      x1 =  rand(100); x2 = x1 + rand(200)
      y1 = -rand(100); y2 = y1 + rand(200)
      is = MHL::IntegerVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :intermediate,
          constraints: [ { from: x1, to: x2 },
                         { from: y1, to: y2 } ],
        },
        logger
      )
      genotype = is.get_random
      _(genotype.size).must_equal 2
      _(genotype[0]).must_be :>=, x1
      _(genotype[0]).must_be :<=, x2
      _(genotype[1]).must_be :>=, y1
      _(genotype[1]).must_be :<=, y2
    end

    it 'should enforce constraints on reproduction' do
      x1 =  rand(100); x2 = x1 + rand(200)
      y1 = -rand(100); y2 = y1 + rand(200)
      is = MHL::IntegerVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :intermediate,
          constraints: [ { from: x1, to: x2 },
                         { from: y1, to: y2 } ],
        },
        logger
      )
      g1 = { genotype: [ x1, y1 ] }
      g2 = { genotype: [ x2, y2 ] }
      a, b = is.reproduce_from(
        g1, g2,
        ERV::RandomVariable.new(distribution: :geometric,
                                args: { probability_of_success: 0.05 }),
        ERV::RandomVariable.new(distribution: :uniform,
                                args: { min_value: -0.25, max_value: 1.25 })
      )
      _(a[:genotype][0]).must_be :>=, x1
      _(a[:genotype][0]).must_be :<=, x2
      _(b[:genotype][1]).must_be :>=, y1
      _(b[:genotype][1]).must_be :<=, y2
    end
  end

  describe 'mutation and recombination options' do
    let :constraints do
      Array.new(6) { { from: 0, to: 5 } }
    end

    it 'should refuse unknown mutation types' do
      assert_raises(ArgumentError) do
        MHL::IntegerVectorGenotypeSpace.new(
          { dimensions: 6, recombination_type: :uniform, mutation_type: :something,
            constraints: constraints }, logger)
      end
    end

    it 'should refuse random resetting mutation without constraints' do
      assert_raises(ArgumentError) do
        MHL::IntegerVectorGenotypeSpace.new(
          { dimensions: 6, recombination_type: :uniform, mutation_type: :reset }, logger)
      end
    end

    it 'should refuse mutation rates outside the [0,1] range' do
      is = MHL::IntegerVectorGenotypeSpace.new(
        { dimensions: 6, recombination_type: :uniform, constraints: constraints }, logger)
      _(is.mutation_rate).must_equal 1.0
      assert_raises(ArgumentError) { is.mutation_rate = 1.5 }
      assert_raises(ArgumentError) { is.mutation_rate = -0.1 }
      is.mutation_rate = 0.2
      _(is.mutation_rate).must_equal 0.2
    end

    it 'should only swap genes between parents with uniform recombination' do
      is = MHL::IntegerVectorGenotypeSpace.new(
        { dimensions: 6, recombination_type: :uniform, mutation_type: :reset,
          mutation_rate: 0.0, constraints: constraints }, logger)
      p1 = { genotype: [0, 1, 2, 3, 4, 5] }
      p2 = { genotype: [5, 4, 3, 2, 1, 0] }
      20.times do
        c1, c2 = is.reproduce_from(p1, p2, nil, nil)
        6.times do |i|
          _([c1[:genotype][i], c2[:genotype][i]].sort).must_equal [p1[:genotype][i], p2[:genotype][i]].sort
        end
      end
      # parents must not be modified
      _(p1[:genotype]).must_equal [0, 1, 2, 3, 4, 5]
      _(p2[:genotype]).must_equal [5, 4, 3, 2, 1, 0]
    end
  end

end
