describe MHL::IntegerVectorGenotypeSpace do

  let :logger do
    l = Logger.new(STDERR)
    l.level = ENV['DEBUG'] ? :debug : :warn
    l
  end

  it 'should refuse to work with non-positive dimensions' do
    expect do
      MHL::IntegerVectorGenotypeSpace.new(
        {
          dimensions: -rand(100),
          recombination_type: :intermediate,
          # random_func: lambda { Array.new(2) { rand(20) } }
        },
        logger
      )
    end.to raise_exception(ArgumentError)
  end

  it 'should refuse to work with non- line or intermediate recombination' do
    expect do
      MHL::IntegerVectorGenotypeSpace.new(
        {
          dimensions: 2,
          recombination_type: :something,
        },
        logger
      )
    end.to raise_exception(ArgumentError)
  end

  with 'constraints' do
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
      expect(genotype.size).to be == 2
      expect(genotype[0]).to be >= x1
      expect(genotype[0]).to be <= x2
      expect(genotype[1]).to be >= y1
      expect(genotype[1]).to be <= y2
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
      expect(a[:genotype][0]).to be >= x1
      expect(a[:genotype][0]).to be <= x2
      expect(b[:genotype][1]).to be >= y1
      expect(b[:genotype][1]).to be <= y2
    end
  end

  with 'mutation and recombination options' do
    let :constraints do
      Array.new(6) { { from: 0, to: 5 } }
    end

    it 'should refuse unknown mutation types' do
      expect do
        MHL::IntegerVectorGenotypeSpace.new(
          { dimensions: 6, recombination_type: :uniform, mutation_type: :something,
            constraints: constraints }, logger)
      end.to raise_exception(ArgumentError)
    end

    it 'should refuse random resetting mutation without constraints' do
      expect do
        MHL::IntegerVectorGenotypeSpace.new(
          { dimensions: 6, recombination_type: :uniform, mutation_type: :reset }, logger)
      end.to raise_exception(ArgumentError)
    end

    it 'should refuse mutation rates outside the [0,1] range' do
      is = MHL::IntegerVectorGenotypeSpace.new(
        { dimensions: 6, recombination_type: :uniform, constraints: constraints }, logger)
      expect(is.mutation_rate).to be == 1.0
      expect { is.mutation_rate = 1.5 }.to raise_exception(ArgumentError)
      expect { is.mutation_rate = -0.1 }.to raise_exception(ArgumentError)
      is.mutation_rate = 0.2
      expect(is.mutation_rate).to be == 0.2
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
          expect([c1[:genotype][i], c2[:genotype][i]].sort).to be == [p1[:genotype][i], p2[:genotype][i]].sort
        end
      end
      # parents must not be modified
      expect(p1[:genotype]).to be == [0, 1, 2, 3, 4, 5]
      expect(p2[:genotype]).to be == [5, 4, 3, 2, 1, 0]
    end
  end

end
