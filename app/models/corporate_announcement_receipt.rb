# frozen_string_literal: true

class CorporateAnnouncementReceipt < ApplicationRecord
  belongs_to :corporate_announcement
  belongs_to :user

  def readonly?
    persisted? || super
  end
end
