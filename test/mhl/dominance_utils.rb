describe MHL::DominanceUtils do
  with '.dominates?' do
    it 'should return true when a dominates b in all objectives' do
      expect(MHL::DominanceUtils.dominates?([1.0, 2.0], [3.0, 4.0])).to be_truthy
    end

    it 'should return true when a dominates b (equal in one, better in another)' do
      expect(MHL::DominanceUtils.dominates?([1.0, 2.0], [1.0, 3.0])).to be_truthy
    end

    it 'should return false when a and b are equal' do
      expect(MHL::DominanceUtils.dominates?([1.0, 2.0], [1.0, 2.0])).to be_falsey
    end

    it 'should return false when a is worse in one objective' do
      expect(MHL::DominanceUtils.dominates?([1.0, 4.0], [2.0, 3.0])).to be_falsey
    end

    it 'should return false when b dominates a' do
      expect(MHL::DominanceUtils.dominates?([3.0, 4.0], [1.0, 2.0])).to be_falsey
    end
  end

  with '.fast_non_dominated_sort' do
    it 'should place all non-dominated solutions in the first front' do
      population = [
        { objectives: [1.0, 3.0] },
        { objectives: [2.0, 2.0] },
        { objectives: [3.0, 1.0] }
      ]

      fronts = MHL::DominanceUtils.fast_non_dominated_sort(population)

      expect(fronts.size).to be == 1
      expect(fronts[0].sort).to be == [0, 1, 2]
    end

    it 'should correctly sort into multiple fronts' do
      population = [
        { objectives: [1.0, 4.0] },  # front 0
        { objectives: [2.0, 3.0] },  # front 0
        { objectives: [3.0, 2.0] },  # front 0
        { objectives: [2.0, 4.0] },  # front 1 (dominated by 0)
        { objectives: [3.0, 3.0] },  # front 1 (dominated by 1)
        { objectives: [4.0, 4.0] } # front 2 (dominated by 3,4 and transitively by 0,1,2)
      ]

      fronts = MHL::DominanceUtils.fast_non_dominated_sort(population)

      expect(fronts.size).to be == 3
      expect(fronts[0].sort).to be == [0, 1, 2]
      expect(fronts[1].sort).to be == [3, 4]
      expect(fronts[2].sort).to be == [5]
    end

    it 'should handle a single individual' do
      population = [{ objectives: [1.0, 2.0] }]

      fronts = MHL::DominanceUtils.fast_non_dominated_sort(population)

      expect(fronts.size).to be == 1
      expect(fronts[0]).to be == [0]
    end
  end

  with '.crowding_distance_assignment' do
    it 'should assign infinite distance to boundary solutions' do
      population = [
        { objectives: [1.0, 5.0] },
        { objectives: [3.0, 3.0] },
        { objectives: [5.0, 1.0] }
      ]
      front = [0, 1, 2]

      distances = MHL::DominanceUtils.crowding_distance_assignment(front, population)

      expect(distances[0]).to be == Float::INFINITY
      expect(distances[2]).to be == Float::INFINITY
    end

    it 'should assign finite distance to interior solutions' do
      population = [
        { objectives: [1.0, 5.0] },
        { objectives: [3.0, 3.0] },
        { objectives: [5.0, 1.0] }
      ]
      front = [0, 1, 2]

      distances = MHL::DominanceUtils.crowding_distance_assignment(front, population)

      expect(distances[1] > 0.0).to be_truthy
      expect(distances[1] < Float::INFINITY).to be_truthy
    end

    it 'should handle fronts with two solutions' do
      population = [
        { objectives: [1.0, 3.0] },
        { objectives: [3.0, 1.0] }
      ]
      front = [0, 1]

      distances = MHL::DominanceUtils.crowding_distance_assignment(front, population)

      expect(distances[0]).to be == 0.0
      expect(distances[1]).to be == 0.0
    end

    it 'should handle identical objective values gracefully' do
      population = [
        { objectives: [1.0, 1.0] },
        { objectives: [1.0, 1.0] },
        { objectives: [1.0, 1.0] }
      ]
      front = [0, 1, 2]

      distances = MHL::DominanceUtils.crowding_distance_assignment(front, population)

      # boundary points still get infinity; interior stays finite
      # (range is zero so no contribution from either objective)
      distances.each_value { |d| expect(d >= 0.0).to be_truthy }
    end
  end
end
