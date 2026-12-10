# frozen_string_literal: true

module CategoriesHelper
  def category_ids_from_param(categories_ids)
    categories_ids.split(',').map(&:to_i).select(&:positive?)
  end

  def import_categories_into_account(categories, import_to_account)
    error = nil
    begin
      Category.transaction do
        categories.each do |category|
          new_category = category.dup
          new_category.account = import_to_account
          new_category.save!
        end
      end
    rescue Exception => e
      error = "Oops! Something went wrong. Please try again later."
    end
    error
  end
end
