terraform {
  # import ブロックでの for_each サポートのため v1.7.0 以上を指定
  required_version = ">= 1.7.0"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.2"
    }
  }

  # GitHub Actionsでステートを永続化するためのリモートバックエンド設定
  cloud {
    organization = "ciderlabs" # HCP Terraformで作成した組織名
    workspaces {
      name = "manage-repos" # ワークスペース名
    }
  }
}

provider "github" {
  # GITHUB_TOKEN は環境変数から自動読み込み（個人アカウント luthpg 用）
}

# ciderjs Organization 用の GitHub トークン（未指定時は GITHUB_TOKEN にフォールバック）
variable "ciderjs_github_token" {
  type        = string
  description = "GitHub token for ciderjs organization (optional; falls back to GITHUB_TOKEN)"
  default     = null
  sensitive   = true
}

provider "github" {
  alias = "ciderjs"
  owner = "ciderjs"
  token = var.ciderjs_github_token != null && var.ciderjs_github_token != "" ? var.ciderjs_github_token : null
}

# 1. GitHub Variables / microCMS から JSON 文字列で受け取る変数定義
variable "repositories" {
  type        = string
  description = "JSON string containing repository configurations"
}

# 2. 受け取った JSON 文字列をパースして owner ごとに locals 化
locals {
  repositories_list = jsondecode(var.repositories)
  personal_repos = {
    for repo in local.repositories_list : repo.name => repo
    if lower(lookup(repo, "owner", "luthpg")) == "luthpg"
  }
  ciderjs_repos = {
    for repo in local.repositories_list : repo.name => repo
    if lower(lookup(repo, "owner", "luthpg")) == "ciderjs"
  }
}

# 3. 既存のリポジトリを自動でStateに取り込むインポート設定 (Terraform 1.7+)
import {
  for_each = local.personal_repos
  to       = module.github_repositories[each.key].github_repository.repo
  id       = each.key
}

import {
  for_each = local.ciderjs_repos
  to       = module.ciderjs_repositories[each.key].github_repository.repo
  id       = each.key
}

# 4. ループ処理でモジュール呼び出し（個人アカウント luthpg 用・既存State維持）
module "github_repositories" {
  source   = "./modules/repository"
  for_each = local.personal_repos

  repo_name                       = each.value.name
  description                     = lookup(each.value, "description", "")
  homepage_url                    = lookup(each.value, "homepage_url", null)
  use_github_pages                = lookup(each.value, "use_github_pages", false)
  allowed_actions                 = lookup(each.value, "allowed_actions", null)
  required_status_checks_contexts = lookup(each.value, "required_status_checks_contexts", [])
  topics                          = lookup(each.value, "topics", [])
  has_discussions                 = lookup(each.value, "has_discussions", false)
}

# 5. ループ処理でモジュール呼び出し（ciderjs Organization 用）
module "ciderjs_repositories" {
  source   = "./modules/repository"
  for_each = local.ciderjs_repos

  providers = {
    github = github.ciderjs
  }

  owner                           = "ciderjs"
  repo_name                       = each.value.name
  description                     = lookup(each.value, "description", "")
  homepage_url                    = lookup(each.value, "homepage_url", null)
  use_github_pages                = lookup(each.value, "use_github_pages", false)
  allowed_actions                 = lookup(each.value, "allowed_actions", null)
  required_status_checks_contexts = lookup(each.value, "required_status_checks_contexts", [])
  topics                          = lookup(each.value, "topics", [])
  has_discussions                 = lookup(each.value, "has_discussions", false)
}

# luthpg -> ciderjs 移管済みリポジトリの旧State切り離し（実体は削除しない）
# removed ブロックは for_each のインスタンスキーを直接指定できないため moved 経由で外す
# ciderjs 側への移行適用完了後にこの2ブロックは削除可能
moved {
  from = module.github_repositories["dgs"]
  to   = module.legacy_dgs
}

removed {
  from = module.legacy_dgs

  lifecycle {
    destroy = false
  }
}
