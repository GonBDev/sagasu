Rails.application.routes.draw do
  post "captured_orders", to: "captured_orders#create"
get "demo/projects", to: "demo_projects#index", as: :demo_projects
get "demo/projects/:slug", to: "demo_projects#show", as: :demo_project
  devise_for :users, controllers: { registrations: "users/registrations" }
  root to: "pages#home"
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
  resources :projects, only: %i[index new create show] do
    resources :items, only: %i[create edit update]
  end

  resources :suppliers, only: :index
end
