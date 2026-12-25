require "test_helper"

class FinanceVersionTest < ActiveSupport::TestCase
  test "source checkouts without generated metadata have a valid development version" do
    path = Rails.root.join(".sure-version")
    Rails.root.stubs(:join).with(".sure-version").returns(path)
    path.stubs(:read).raises(Errno::ENOENT)
    Finance.stubs(:commit_sha).returns("abc123def")
    assert_equal "0.0.0-dev.abc123def", Finance.version.to_s
    assert Finance.version.prerelease?
  end

  test "blank metadata preserves the commit and missing commits use unknown" do
    path = Rails.root.join(".sure-version")
    Rails.root.stubs(:join).with(".sure-version").returns(path)
    [ "", " \n" ].each do |content|
      path.stubs(:read).returns(content)
      Finance.stubs(:commit_sha).returns("123abc")
      assert_equal "0.0.0-dev.123abc", Finance.version.to_s
      Finance.stubs(:commit_sha).returns(nil)
      assert_equal "0.0.0-dev.unknown", Finance.version.to_s
    end
    path.stubs(:read).raises(Errno::ENOENT)
    assert_equal "0.0.0-dev.unknown", Finance.version.to_s
  end

  test "packaged applications report the generated release identity" do
    path = Rails.root.join(".sure-version")
    Rails.root.stubs(:join).with(".sure-version").returns(path)
    path.stubs(:read).returns("2026.10.28\n")
    assert_equal "2026.10.28", Finance.version.to_s
    assert_equal "v2026.10.28", Finance.version.to_release_tag
    assert_not Finance.version.prerelease?
  end
end
